// Twiggy mechanism and serial drive. The two heads run in opposite track
// order. PA5 selects the sense bank directly, but the Mac driver at $401AC2
// clears PA5 for header side 1 (DC42 block 851).
module twiggy_drive (
    input wire clk, cep, cen, _reset,
    input wire selected, side, insertDisk, button,
    input wire [3:0] ph,
    input wire [8:0] disk_pwm,
    input wire dskReadAck,
    input wire [7:0] dskReadData,
    input wire writeReq, writeProtect,
    input wire [7:0] writeData,
    output wire sense, diskEject, motor, act,
    output reg readTransition,
    output reg [21:0] dskReadAddr,
    output wire [21:0] dskWriteAddr,
    output wire [15:0] dskWriteData,
    output wire dskWriteReq,
    input wire dskWriteAck,
    output wire dskCommitDone,
    output wire [21:0] dskCommitAddr
);
    // Carriage, sense mux and eject latch adapted from Apple-Lisa_MiSTer
    // rtl/sony_drive.sv (twiggy_mechanism). Eight transitions per track.
    reg [8:0] position;
    reg [1:0] last_phase;
    reg known, pressed;
    reg [2:0] phase;
    always @* begin
        case (ph)
            4'b0011: phase = 0;
            4'b0110: phase = 1;
            4'b1100: phase = 2;
            4'b1001: phase = 3;
            default: phase = 4;
        endcase
    end
    wire [1:0] delta = phase[1:0] - last_phase;
    assign diskEject = position == 432;
    always @(posedge clk) begin
        if (!_reset || diskEject) begin
            position <= 16;
            known <= 0;
        end else if (selected && !phase[2]) begin
            known <= 1;
            last_phase <= phase[1:0];
            if (known && delta == 1) position <= position + 1'b1;
            if (known && delta == 3 && position != 0) position <= position - 1'b1;
        end
        if (!_reset || diskEject || !insertDisk) pressed <= 0;
        else if (button) pressed <= 1;
        else if (selected && ph[2]) pressed <= 0;
    end
    // $40239C times eight positive tach edges with VIA T2. The target
    // speeds in $402304 imply half-periods of 16500..11250 CPU ticks.
    // Approximate a linear motor response across the 400 PWM settings.
    reg tach;
    reg [14:0] ticks;
    reg [14:0] period;
    always @(posedge clk) begin
        period <= 15'd19000 - disk_pwm * 15'd24;
        if (!_reset) begin
            ticks <= 0;
            tach <= 0;
        end else if (cep) begin
            if (ticks >= period - 1'b1) begin
                ticks <= 0;
                tach <= !tach;
            end else ticks <= ticks + 1'b1;
        end
    end

    // CAL asserts just outside track zero. $4022AE reads the disk switch,
    // then raises PH2 and reads write protect.
    wire cal = position <= 12;
    wire present = ph[2] ? writeProtect : insertDisk;
    assign sense = selected && (ph[0] ? (side ? present : cal)
                                      : ph[2] ? tach : (side ? pressed : 1'b1));
    wire [8:0] distance = position - 9'd12;
    wire [5:0] cylinder = cal ? 6'd0 : position >= 372 ? 6'd45 : distance[8:3];
    // $401BC0 seeks toward CAL with phase sequence 3,9,C,6, then
    // assigns step 368 after backing off CAL. That is side 1 track 0.
    wire [5:0] track = side ? 6'd45 - cylinder : cylinder;
    assign motor = selected;
    assign act = selected && insertDisk;

    // Zone start offsets in a single 851-sector side.
    reg [4:0] spt;
    reg [10:0] base;
    always @* begin
        if      (track <  4) begin spt = 22; base =   0; end
        else if (track < 11) begin spt = 21; base =   4; end
        else if (track < 17) begin spt = 20; base =  15; end
        else if (track < 23) begin spt = 19; base =  32; end
        else if (track < 29) begin spt = 18; base =  55; end
        else if (track < 35) begin spt = 17; base =  84; end
        else if (track < 42) begin spt = 16; base = 119; end
        else                 begin spt = 15; base = 161; end
    end

    wire [4:0] sector;
    wire [9:0] offset;
    reg [10:0] first, block;
    reg ack;
    reg [7:0] sample;
    always @(posedge clk) begin
        first <= base + track * spt + (side ? 11'd0 : 11'd851);
        block <= first + {6'd0,sector};
        // The loader already skips the header. Tags follow all 1702
        // data sectors, 12 bytes each. Keep trailers within the image.
        if (offset >= 524 || block >= 1702)
            dskReadAddr <= 0;
        else if (offset < 12)
            dskReadAddr <= 22'd871424 + {8'd0,block,3'd0} + {9'd0,block,2'd0} + {12'd0,offset};
        else
            dskReadAddr <= {2'd0,block,9'd0} + {12'd0,offset} - 22'd12;
        if (cen) ack <= dskReadAck;
        if (cep && ack) sample <= dskReadData;
    end

    // A timing track has no DC42 data. Flush a partial field after seeks
    // and head changes. The repeating sync gap hides SDRAM pipeline latency.
    reg [6:0] head;
    always @(posedge clk) head <= {side,track};
    wire restart = !_reset || !insertDisk || cal || position >= 380 || head != {side,track};

    twiggy_writer writer (
        .clk(clk), .reset(!_reset || !insertDisk || diskEject),
        .ready(writeReq && selected && !writeProtect), .data(writeData),
        .on_track(!restart), .first(first), .spt(spt),
        .wr_addr(dskWriteAddr), .wr_data(dskWriteData), .wr_req(dskWriteReq),
        .wr_ack(dskWriteAck), .commit(dskCommitDone), .commit_addr(dskCommitAddr)
    );
    wire [7:0] code;
    wire sync;
    reg [3:0] divider, left;
    reg [8:0] shift;
    wire advance = cep && selected && divider == 0 && left == 0;
    twiggy_encoder encoder (
        .clk(clk), .reset(restart), .advance(advance), .side(!side),
        .track(track), .spt(spt), .data(sample), .sector(sector),
        .offset(offset), .code(code), .sync(sync)
    );

    // Mode $1F: 16 x 8 MHz ticks per cell. FF self-sync adds two zero
    // cells. The IWM detects the leading edge of a four-tick pulse.
    always @(posedge clk) begin
        if (restart || !selected) begin
            readTransition <= 0;
            if (restart) begin
                divider <= 0;
                left <= 0;
            end
        end else if (cep) begin
            divider <= divider + 4'd1;
            if (divider == 4) readTransition <= 0;
            if (divider == 0) begin
                if (left == 0) begin
                    readTransition <= code[7];
                    shift <= {code[6:0],2'b00};
                    left <= sync ? 4'd9 : 4'd7;
                end else begin
                    readTransition <= shift[8];
                    shift <= {shift[7:0],1'b0};
                    left <= left - 4'd1;
                end
            end
        end
    end
endmodule

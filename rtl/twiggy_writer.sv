// Twiggy write path. Decodes D5 AA AD data fields from the IWM write stream
// (the 6-and-2 scheme of floppy_track_decoder.v, with up to 22 sectors),
// then copies the 12 tag and 512 data bytes into the image in SDRAM and
// names every touched 512-byte block for the SD writer. Addresses are image
// relative, like twiggy_drive's read address. Header writes are ignored.
module twiggy_writer (
    input wire clk, reset,
    input wire ready,              // one written disk byte
    input wire [7:0] data,
    input wire on_track,           // the head is over a data track
    input wire [10:0] first,       // image block of sector 0 under the head
    input wire [4:0] spt,
    output reg [21:0] wr_addr,
    output reg [15:0] wr_data,
    output reg wr_req,
    input wire wr_ack,
    output reg commit,             // one clock per touched block
    output reg [21:0] commit_addr
);
    function automatic [6:0] nibble(input [7:0] b);   // {valid, value}
        case (b)
            8'h96: nibble = 7'h40; 8'h97: nibble = 7'h41; 8'h9a: nibble = 7'h42;
            8'h9b: nibble = 7'h43; 8'h9d: nibble = 7'h44; 8'h9e: nibble = 7'h45;
            8'h9f: nibble = 7'h46; 8'ha6: nibble = 7'h47; 8'ha7: nibble = 7'h48;
            8'hab: nibble = 7'h49; 8'hac: nibble = 7'h4a; 8'had: nibble = 7'h4b;
            8'hae: nibble = 7'h4c; 8'haf: nibble = 7'h4d; 8'hb2: nibble = 7'h4e;
            8'hb3: nibble = 7'h4f; 8'hb4: nibble = 7'h50; 8'hb5: nibble = 7'h51;
            8'hb6: nibble = 7'h52; 8'hb7: nibble = 7'h53; 8'hb9: nibble = 7'h54;
            8'hba: nibble = 7'h55; 8'hbb: nibble = 7'h56; 8'hbc: nibble = 7'h57;
            8'hbd: nibble = 7'h58; 8'hbe: nibble = 7'h59; 8'hbf: nibble = 7'h5a;
            8'hcb: nibble = 7'h5b; 8'hcd: nibble = 7'h5c; 8'hce: nibble = 7'h5d;
            8'hcf: nibble = 7'h5e; 8'hd3: nibble = 7'h5f; 8'hd6: nibble = 7'h60;
            8'hd7: nibble = 7'h61; 8'hd9: nibble = 7'h62; 8'hda: nibble = 7'h63;
            8'hdb: nibble = 7'h64; 8'hdc: nibble = 7'h65; 8'hdd: nibble = 7'h66;
            8'hde: nibble = 7'h67; 8'hdf: nibble = 7'h68; 8'he5: nibble = 7'h69;
            8'he6: nibble = 7'h6a; 8'he7: nibble = 7'h6b; 8'he9: nibble = 7'h6c;
            8'hea: nibble = 7'h6d; 8'heb: nibble = 7'h6e; 8'hec: nibble = 7'h6f;
            8'hed: nibble = 7'h70; 8'hee: nibble = 7'h71; 8'hef: nibble = 7'h72;
            8'hf2: nibble = 7'h73; 8'hf3: nibble = 7'h74; 8'hf4: nibble = 7'h75;
            8'hf5: nibble = 7'h76; 8'hf6: nibble = 7'h77; 8'hf7: nibble = 7'h78;
            8'hf9: nibble = 7'h79; 8'hfa: nibble = 7'h7a; 8'hfb: nibble = 7'h7b;
            8'hfc: nibble = 7'h7c; 8'hfd: nibble = 7'h7d; 8'hfe: nibble = 7'h7e;
            8'hff: nibble = 7'h7f;
            default: nibble = 7'h00;
        endcase
    endfunction
    wire [6:0] n = nibble(data);

    localparam SCAN = 0, SECT = 1, BODY = 2, SUM = 3, TRAIL = 4, COPY = 5,
               BLOCKS = 6;
    reg [2:0] state;
    reg [15:0] history;
    reg [10:0] block;
    reg [7:0] group;               // 0..174; the last group has 2 bytes
    reg [1:0] count;               // nibbles held in this group
    reg [5:0] hi, lo0, lo1;
    reg [7:0] c1, c2, c3;
    reg [9:0] index;               // payload byte, 0..523
    reg [1:0] sum;
    reg [5:0] s0, s1, s2;

    // Checksum chain of floppy_track_decoder.v for one complete group.
    wire last = group == 174;
    wire [7:0] rc1 = {c1[6:0], c1[7]};
    wire [7:0] a = {hi[5:4], lo0} ^ rc1;
    wire [8:0] sa = {1'b0, c3} + {1'b0, a} + {8'd0, c1[7]};
    // The short last group completes on its third nibble.
    wire [7:0] b = {hi[3:2], last ? n[5:0] : lo1} ^ sa[7:0];
    wire [8:0] sb = {1'b0, c2} + {1'b0, b} + {8'd0, sa[8]};
    wire [7:0] c = {hi[1:0], n[5:0]} ^ sb[7:0];

    // Payload buffer, written by the group pipeline and read by the copy.
    reg [7:0] payload [0:523];
    reg [7:0] p0, p1, p2;
    reg [1:0] pending;
    reg [9:0] at;
    reg [8:0] word;                // 0..261: six tag words, then data
    reg [1:0] step;
    reg [7:0] even, rd;
    always @(posedge clk) rd <= payload[{word, step == 2}];

    wire [21:0] data_at = {2'd0, block, 9'd0};
    wire [21:0] tags_at = 22'd871424 + {8'd0, block, 3'd0} + {9'd0, block, 2'd0};
    reg [1:0] which;

    always @(posedge clk) begin
        commit <= 0;
        if (pending != 0) begin
            payload[at] <= p0;
            {p0, p1} <= {p1, p2};
            at <= at + 10'd1;
            pending <= pending - 2'd1;
        end
        if (reset) begin
            state <= SCAN;
            history <= 0;
            wr_req <= 0;
            pending <= 0;
        end else case (state)
            SCAN: if (ready) begin
                history <= {history[7:0], data};
                if ({history, data} == 24'hd5aaad && on_track) state <= SECT;
            end
            SECT: if (ready) begin
                state <= SCAN;
                history <= 0;
                if (n[6] && n[5:0] < {1'b0, spt}) begin
                    block <= first + {6'd0, n[4:0]};
                    state <= BODY;
                    group <= 0;
                    count <= 0;
                    {c1, c2, c3} <= 0;
                    index <= 0;
                end
            end
            BODY: if (ready) begin
                if (!n[6]) begin
                    state <= SCAN;
                    history <= 0;
                end else if (count == 3 || (last && count == 2)) begin
                    p0 <= a;
                    p1 <= b;
                    p2 <= c;
                    at <= index;
                    pending <= last ? 2'd2 : 2'd3;
                    index <= index + 10'd3;
                    c3 <= sa[7:0];
                    c2 <= sb[7:0];
                    c1 <= last ? rc1 : rc1 + c + {7'd0, sb[8]};
                    count <= 0;
                    group <= group + 8'd1;
                    if (last) begin
                        state <= SUM;
                        sum <= 0;
                    end
                end else begin
                    case (count)
                        0: hi <= n[5:0];
                        1: lo0 <= n[5:0];
                        default: lo1 <= n[5:0];
                    endcase
                    count <= count + 2'd1;
                end
            end
            SUM: if (ready) begin
                case (sum)
                    0: s0 <= n[5:0];
                    1: s1 <= n[5:0];
                    2: s2 <= n[5:0];
                    default: ;
                endcase
                sum <= sum + 2'd1;
                if (!n[6]) begin
                    state <= SCAN;
                    history <= 0;
                end else if (sum == 3) begin
                    state <= TRAIL;
                    history <= 0;
                    if (s0 != {c3[7:6], c2[7:6], c1[7:6]} || s1 != c3[5:0] ||
                        s2 != c2[5:0] || n[5:0] != c1[5:0])
                        state <= SCAN;
                end
            end
            TRAIL: if (ready) begin
                history <= {history[7:0], data};
                if (history[7:0] == 8'hde && data == 8'haa) begin
                    state <= COPY;
                    word <= 0;
                    step <= 0;
                end else if (history[7:0] != 0 || data != 8'hde)
                    state <= SCAN;
            end
            // Two buffer reads per word: even byte, then odd.
            COPY: begin
                if (step == 0) step <= 1;
                else if (step == 1) begin
                    step <= 2;
                end else if (step == 2) begin
                    even <= rd;
                    step <= 3;
                end else if (!wr_req) begin
                    wr_addr <= word < 6 ? tags_at + {12'd0, word, 1'b0}
                                        : data_at + {12'd0, word - 9'd6, 1'b0};
                    wr_data <= {even, rd};
                    wr_req <= 1;
                end else if (wr_ack) begin
                    wr_req <= 0;
                    step <= 0;
                    word <= word + 9'd1;
                    if (word == 261) begin
                        state <= BLOCKS;
                        which <= 0;
                    end
                end
            end
            // The first and last byte of each region. The DC42 header shifts
            // every sector across two SD blocks; duplicates are harmless.
            BLOCKS: begin
                commit <= 1;
                case (which)
                    0: commit_addr <= tags_at;
                    1: commit_addr <= tags_at + 22'd11;
                    2: commit_addr <= data_at;
                    default: commit_addr <= data_at + 22'd511;
                endcase
                which <= which + 2'd1;
                if (which == 3) state <= SCAN;
            end
            default: state <= SCAN;
        endcase
    end
endmodule

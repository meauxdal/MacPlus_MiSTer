// Traverse the carriage in both directions using only drive pins.
module tb_twiggy_drive;
    bit clk, reset_n, side, inserted, protect = 1;
    bit selected = 1;
    reg [3:0] ph;
    wire sense, eject;
    wire [21:0] addr;
    always #5 clk = !clk;
    twiggy_drive dut(.clk(clk), .cep(1'b1), .cen(1'b1), ._reset(reset_n),
        .selected(selected), .side(side), .insertDisk(inserted), .button(1'b0),
        .ph(ph), .disk_pwm(9'd200), .dskReadAck(1'b1), .dskReadData(8'h00),
        .dskReadAddr(addr), .sense(sense), .diskEject(eject),
        .writeReq(1'b0), .writeProtect(protect), .writeData(8'h00),
        .dskWriteAck(1'b0));

    integer phase = 0;
    task step(input integer direction);
        begin
            phase = (phase + direction) & 3;
            case (phase)
                0: ph = 3;
                1: ph = 6;
                2: ph = 12;
                3: ph = 9;
            endcase
            @(negedge clk);
        end
    endtask

    // Expected numbers of tracks per speed zone, outer to inner.
    integer zone_tracks[0:7];
    integer head, zone, track, block_num, j;
    initial begin
        zone_tracks[0]=4; zone_tracks[1]=7; zone_tracks[2]=6; zone_tracks[3]=6;
        zone_tracks[4]=6; zone_tracks[5]=6; zone_tracks[6]=7; zone_tracks[7]=4;
        repeat (3) @(negedge clk);
        reset_n = 1;
        side = 1;
        ph = 1;
        #1;
        if (sense !== 0) $fatal(1,"Empty drive");
        inserted = 1;
        #1;
        if (sense !== 1) $fatal(1,"Missing disk");
        ph = 5;
        #1;
        if (sense !== 1) $fatal(1,"Missing write protection");
        protect = 0;
        #1;
        if (sense !== 0) $fatal(1,"Writable disk reads protected");
        side = 0;
        ph = 0;
        #1;
        if (sense !== 1) $fatal(1,"Idle sense not high");
        @(negedge clk);
        step(0);
        repeat (4) step(-1);
        if (sense !== 1) $fatal(1,"CAL did not assert");
        repeat (4) step(1);
        if (sense !== 0) $fatal(1,"CAL did not clear");
        for (head=0; head<2; head=head+1) begin
            side = head;
            track = 0;
            block_num = head ? 0 : 851;
            for (zone=0; zone<8; zone=zone+1)
                for (j=0; j<zone_tracks[zone]; j=j+1) begin
                    repeat (6) @(negedge clk);
                    if (dut.track !== track || dut.spt !== 22-zone ||
                        addr !== 871424 + 12*block_num)
                        $fatal(1,"Head %d track %d tag address %d",head,track,addr);
                    block_num = block_num + 22-zone;
                    track = track + 1;
                    if (track < 46) repeat (8) step(head ? -1 : 1);
                end
            if (block_num != (head ? 851 : 1702)) $fatal(1,"Side length");
        end
        repeat (416) step(1);
        if (eject !== 1) $fatal(1,"Eject ramp");
        $display("PASS Twiggy sense, CAL, 92 tracks, zone offsets and eject");
        $finish;
    end
endmodule

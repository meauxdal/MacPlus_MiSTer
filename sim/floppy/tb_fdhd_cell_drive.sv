`timescale 1ns/1ps
module tb_fdhd_cell_drive;
    reg clk = 0, reset_n = 0, disk_in = 0;
    always #5 clk = ~clk;
    reg [5:0] phase = 0;
    always @(posedge clk) phase <= phase + 1'b1;
    wire cep = phase[1:0] == 0;
    wire cen = phase[1:0] == 2;
    wire slot = phase[5:2] == 4;
    reg [7:0] image [0:2047];
    wire [21:0] addr, write_addr, commit_addr;
    wire [15:0] write_data;
    wire write_req, commit_done;
    wire write_ack = write_req && phase == 40;
    reg commit_ready = 0;
    integer commits = 0;
    always @(posedge clk) begin
        if (write_ack) begin
            image[write_addr] <= write_data[15:8];
            image[write_addr+1] <= write_data[7:0];
        end
        if (commit_done) begin
            if (commits == 0 && commit_addr != 0) $fatal(1, "header must commit first");
            if (commits == 1 && commit_addr != 1536) $fatal(1, "wrong track block commit");
            commits <= commits + 1;
        end
    end
    wire [7:0] data = image[addr];
    fdhd_cell_drive dut (
        .clk(clk), .reset_n(reset_n), .c16_en(phase[0]), .cep(cep), .cen(cen),
        .enbl_n(1'b1), .sel(1'b0), .superdrive(1'b1), .ph(4'b0),
        .disk_in(disk_in), .image_loaded(disk_in),
        .img_ds(1'b0), .img_800k(1'b0), .img_tags(1'b0), .img_mfm(1'b0),
        .img_hd(1'b0), .wprot(1'b0), .dc42(1'b0),
        .moof_bytes(23'd2048), .moof_period(23'd313344),
        .wrreq_n(1'b1), .wrdata(1'b1), .sense(), .eject(), .motor(),
        .read_addr(addr), .read_ack(slot), .read_data(data),
        .write_addr(write_addr), .write_data(write_data), .write_req(write_req), .write_ack(write_ack),
        .commit_done(commit_done), .commit_addr(commit_addr), .commit_ready(commit_ready)
    );
    integer i, reads = 0;
    always @(posedge clk) if (dut.enc_ack && dut.enc_req) begin
        if (dut.enc_data !== {image[2*dut.enc_addr], image[2*dut.enc_addr+1]})
            $fatal(1, "byte slot adapter returned wrong word at %h", dut.enc_addr);
        reads <= reads + 1;
    end
    task mount;
        disk_in = 0;
        repeat (80) @(negedge clk);
        disk_in = 1;
        wait (dut.trk_valid);
        @(negedge clk);
    endtask
    initial begin
        for (i=0; i<2048; i=i+1) image[i] = 0;
        // Side 0 maps to descriptor 0. Side 1 is blank.
        for (i=88; i<248; i=i+1) image[i] = 8'hff;
        image[88] = 0;
        image[8]=8'hab; image[9]=8'hcd; image[10]=8'hef; image[11]=8'h12;
        image[256] = 3; image[258] = 1; image[260] = 16;
        image[1536] = 8'ha5; image[1537] = 8'h3c;
        repeat (4) @(negedge clk);
        reset_n = 1;
        mount;
        if (dut.moof_cells !== 18'd16 || reads < 6)
            $fatal(1, "valid MOOF track did not load through byte slots");
        for (i=0; i<16; i=i+1)
            if (dut.encoder.tbuf[i] !== ((16'ha53c >> (15-i)) & 1'b1))
                $fatal(1, "MOOF cell ordering mismatch at %0d", i);
        // Record one changed cell through the shared encoder and Plus write port.
        force dut.trk_addr = 0;
        force dut.trk_side = 0;
        force dut.trk_we = 1;
        force dut.trk_wbit = 0;
        @(negedge clk);
        release dut.trk_we;
        release dut.trk_wbit;
        release dut.trk_addr;
        release dut.trk_side;
        force dut.arc_done = 1;
        @(negedge clk);
        release dut.arc_done;
        wait(dut.crc_state == 5);
        repeat(20) @(negedge clk);
        if(commits != 0) $fatal(1, "commit backpressure ignored");
        commit_ready = 1;
        wait(commits == 2);
        @(negedge clk);
        if ({image[8],image[9],image[10],image[11]} !== 0)
            $fatal(1, "MOOF CRC was retained after recording");
        if ({image[1536],image[1537]} !== 16'h253c)
            $fatal(1, "recorded cells did not reach the image");
        // Full-width block address must be rejected before truncation.
        disk_in = 0;
        repeat (80) @(negedge clk);
        image[257] = 8'h20;
        mount;
        if (dut.moof_cells !== 0) $fatal(1, "invalid block aliased into image");
        // A descriptor with insufficient allocated blocks is blank too.
        disk_in = 0;
        repeat (80) @(negedge clk);
        image[257] = 0; image[258] = 0;
        mount;
        if (dut.moof_cells !== 0) $fatal(1, "zero block count accepted");
        $display("PASS: FDHD byte slots, MOOF loading and descriptor bounds");
        $finish;
    end
    initial begin #20000000; $fatal(1, "timeout"); end
endmodule

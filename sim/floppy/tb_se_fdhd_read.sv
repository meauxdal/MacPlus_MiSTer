`timescale 1ns/1ps
module tb_se_fdhd_read;
    reg clk = 0, reset_n = 0, inserted = 0;
    always #5 clk = ~clk;
    reg [3:0] phase = 0;
    always @(posedge clk) phase <= phase + 1'b1;
    wire cep = phase[1:0] == 3;
    wire cen = phase[1:0] == 1;
    // Use more slots in this single-drive fixture to reduce encode time.
    wire read_ack = phase[3:2] == 1;
    reg selected = 0, cpu_read = 1;
    reg [3:0] rs = 0;
    reg [7:0] wdata = 0;
    reg media_mfm = 0, side = 0;
    wire [7:0] via_pa = {2'b00, side, 1'b1, 4'b0000};
    wire [15:0] cpu_out;
    wire [21:0] read_addr;
    wire [7:0] disk_byte = media_mfm ? read_addr[7:0] :
                          read_addr < 22'd6144 ? 8'h00 : 8'hff;

    dataController_top dc (
        .clk32(clk), .clk8_en_p(cep), .clk8_en_n(cen), .clk16_en_p(!phase[0]),
        .machineType(1'b1), ._systemReset(reset_n), .seFDHD(1'b1),
        .dcd_img_mounted(1'b0), .dcd_img_size(64'd0), .dcd_img_readonly(1'b1),
        .fdhdDualInternal(1'b0), .fdhdUpper800k(1'b0),
        .cpuDataIn({8'hff, wdata}), .cpuAddrRegHi(rs), ._cpuUDS(1'b1), ._cpuLDS(!selected),
        ._cpuRW(cpu_read), .cpuDataOut(cpu_out), .selectIWM(selected),
        .insertDisk({1'b0, inserted}), .fdhdImageLoaded({1'b0, inserted}),
        .img800k(2'b00), .mediaSides(2'b00), .diskTags(2'b00),
        .diskMFM({1'b0, media_mfm}), .diskHD({1'b0, media_mfm}),
        .diskMoofBytes(46'd0), .diskMoofPeriod(46'd0),
        .writeProtect(2'b11), .diskCommitReady(2'b00),
        .dskReadAddrInt(read_addr), .dskReadAckInt(read_ack), .dskReadAckExt(1'b0),
        .memoryDataIn({disk_byte, disk_byte}), .dskWriteAckInt(1'b0), .dskWriteAckExt(1'b0)
    );

    reg [7:0] q;
    task access(input [3:0] reg_num, input reading, input [7:0] value);
        @(negedge clk);
        rs = reg_num;
        cpu_read = reading;
        wdata = value;
        selected = 1;
        // The fx68k samples late in the bus cycle, after the SWIM strobe.
        repeat (6) @(negedge clk);
        q = cpu_out[7:0];
        selected = 0;
        repeat (2) @(negedge clk);
    endtask

    task ism_write(input [3:0] reg_num, input [7:0] value);
        access(reg_num, 0, value);
    endtask

    task mfm_byte;
        begin
            do access(15, 1, 0); while (!q[7]);
            if (q[5]) $fatal(1, "MFM read error, handshake %h", q);
            // The Mark register accepts both marked and ordinary bytes.
            access(9, 1, 0);
        end
    endtask

    reg [31:0] prolog = 0;
    integer byte_index;
    localparam [127:0] MFM_PARAMS = 128'h3B571B97_19192F2F_1B1B1818_2E2E4118;

    task mfm_sector;
        integer index;
        begin
            access(8, 1, 0);
            access(13, 1, 0);
            ism_write(15, 8'h57);
            ism_write(15, 8'h17);
            ism_write(15, 8'h57);
            ism_write(15, 8'h57);
            ism_write(6, 8'h38);
            ism_write(5, 8'h20);
            for (index = 0; index < 16; index = index + 1)
                ism_write(3, MFM_PARAMS[index*8 +: 8]);
            ism_write(7, 8'h82);
            ism_write(4, 8'hf2);
            ism_write(4, 8'hfa); // motor on
            ism_write(4, 8'hf2);
            side = 1;
            ism_write(4, 8'hf1);
            ism_write(4, 8'hf9); // select MFM
            ism_write(4, 8'hf1);
            side = 0;
            ism_write(4, 8'hf4); // RDDATA on side zero
            ism_write(7, 8'h08);
            for (index = 0; index < 10; index = index + 1) mfm_byte(); // ID field through CRC
            // The ROM rearms ACTION between fields.
            ism_write(6, 8'h08);
            ism_write(7, 8'h01);
            ism_write(6, 8'h01);
            ism_write(7, 8'h08);
            while (prolog != 32'ha1a1a1fb) begin
                mfm_byte();
                prolog = {prolog[23:0], q};
            end
            for (index = 0; index < 512; index = index + 1) begin
                mfm_byte();
                if (q !== index[7:0])
                    $fatal(1, "MFM sector byte %0d: got %h, expected %h", index, q, index[7:0]);
            end
        end
    endtask
    task gcr_byte;
        begin
            do begin
                repeat (47) @(negedge clk);
                access(12, 1, 0);
            end while (!q[7]);
        end
    endtask

    initial begin
        force dc._cpuReset = reset_n;
        force dc.via_pa_oe = 8'h30;
        force dc.via_pa_o = via_pa;
        repeat (6) @(negedge clk);
        reset_n = 1;
        if ($test$plusargs("mfm")) begin
            media_mfm = 1;
            inserted = 1;
            wait (dc.fdhd_int.trk_valid);
            mfm_sector();
            $display("PASS: SWIM MFM read through the SE CPU bus");
            $finish;
        end
        access(8, 1, 0);
        access(13, 1, 0);
        access(15, 0, 8'h17);
        access(14, 1, 0);
        access(12, 1, 0);
        if (!$test$plusargs("bus")) begin
            inserted = 1;
            wait (dc.fdhd_int.trk_valid);
        end
        access(9, 1, 0);  // enable internal drive
        access(3, 1, 0);  // CA1 set, CA0/CA2/SEL clear: motor command
        access(7, 1, 0);  // LSTRB high
        access(6, 1, 0);
        access(2, 1, 0);  // clear CA1
        access(5, 1, 0);  // CA2 set selects RDDATA on side zero
        if (!dc.fdhd_int.motor) $fatal(1, "GCR motor command failed");
        if ($test$plusargs("bus")) begin
            // A byte that arrives after the read strobe must wait for
            // the next access, which can then acknowledge it.
            fork
                access(12, 1, 0);
                begin
                    do @(posedge clk); while (!dc.fdhd.hit);
                    @(negedge clk);
                    dc.fdhd.rd_latch = 8'hd5;
                end
            join
            if (q !== 8'h00) $fatal(1, "GCR byte arrived after strobe but CPU saw %h", q);
            access(12, 1, 0);
            if (q !== 8'hd5) $fatal(1, "GCR byte unavailable on next read: %h", q);

            @(negedge clk);
            dc.fdhd.ism = 1;
            dc.fdhd.ism_mode = 8'h08;
            dc.fdhd.f_n = 2;
            dc.fdhd.f_b0 = 8'h12;
            dc.fdhd.f_b1 = 8'h34;
            access(8, 1, 0);
            if (q !== 8'h12) $fatal(1, "MFM data read returned %h instead of old FIFO head", q);
            access(8, 1, 0);
            if (q !== 8'h34) $fatal(1, "MFM data read returned %h instead of new FIFO head", q);
            $display("PASS: GCR latch and MFM FIFO hold read data for the CPU");
            $finish;
        end
        while (prolog != 32'hd5aaad96) begin
            gcr_byte();
            prolog = {prolog[23:0], q};
        end
        for (byte_index = 0; byte_index < 703; byte_index = byte_index + 1) begin
            gcr_byte();
            if (q !== 8'h96) $fatal(1, "GCR sector zero byte %0d: got %h, expected 96", byte_index, q);
        end
        $display("PASS: SWIM GCR read through the SE CPU bus");
        $finish;
    end
    initial begin
        #14000000;
        $fatal(1, "floppy read timed out (valid %b, encoder state %0d, sector %0d, cell %0d, prolog %h)",
               dc.fdhd_int.trk_valid, dc.fdhd_int.encoder.st, dc.fdhd_int.encoder.slot,
               dc.fdhd_int.drive.pos, prolog);
    end
endmodule

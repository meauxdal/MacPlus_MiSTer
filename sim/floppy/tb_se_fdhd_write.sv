`timescale 1ns/1ps
module tb_se_fdhd_write;
    reg clk = 0, reset_n = 0, mounted = 0, image_loaded = 0, disk_in = 0, readonly = 0;
    always #5 clk = ~clk;
    reg [5:0] phase = 0;
    always @(posedge clk) phase <= phase + 1'b1;
    wire cep = phase[1:0] == 3;
    wire cen = phase[1:0] == 1;
    wire read_ack = phase[5:2] == 4;
    reg as_n = 1, lds_n = 1, uds_n = 1, lower = 1;
    reg [23:0] address = 0;
    reg [15:0] cpu_in = 0;
    wire select;
    wire [15:0] cpu_out;
    wire [1:0] disk_eject;
    addrDecoder decode(.configROMSize(2'b10), .scsiPresent(1'b1),
        .address(address), ._cpuAS(as_n), .memoryOverlayOn(1'b0), .selectIWM(select));

    localparam IMAGE_BYTES = 3584;
    localparam TRACK_OFFSET = 1536;
    localparam TRACK_CELLS = 16384;
    reg [7:0] sdram [0:IMAGE_BYTES-1], file_bytes [0:IMAGE_BYTES-1];
    wire [21:0] read_addr, write_addr, fetch_addr, commit_addr;
    wire [15:0] write_data, sd_data;
    wire [1:0] write_ds;
    wire write_req, commit_done, commit_ready, fetch_req, sd_wr, busy;
    wire write_ack = write_req && phase == 6'd63;
    wire fetch_ack = fetch_req && !write_req && phase == 6'd63;
    wire [31:0] lba;
    reg sd_ack = 0, sd_stall = 0;
    reg [7:0] sd_addr = 0;
    integer commits = 0, blocks = 0, hits = 0;
    wire [7:0] read_data = sdram[read_addr];
    dataController_top dc(
        .clk32(clk), .clk8_en_p(cep), .clk8_en_n(cen), .clk16_en_p(!phase[0]),
        .machineType(1'b1), ._systemReset(reset_n), .seFDHD(1'b1),
        .cpuDataIn(cpu_in), .cpuAddrRegHi(address[12:9]), ._cpuUDS(uds_n), ._cpuLDS(lds_n),
        .cpuDataOut(cpu_out), .selectIWM(select), .memoryDataIn({read_data, read_data}),
        .insertDisk({1'b0, disk_in}), .fdhdImageLoaded({1'b0, image_loaded}), .diskEject(disk_eject),
        .img800k(2'b00), .mediaSides(2'b01), .diskTags(2'b00),
        .diskDC42(2'b00), .diskMFM(2'b01), .diskHD(2'b01),
        .diskMoofBytes({23'd0, 23'd3584}), .diskMoofPeriod({23'd0, 23'd156672}),
        .writeProtect({1'b0, readonly}), .diskCommitReady({1'b0, commit_ready}),
        .dskReadAddrInt(read_addr), .dskReadAckInt(read_ack), .dskReadAckExt(1'b0),
        .dskWriteAddrInt(write_addr), .dskWriteDataInt(write_data), .dskWriteDsInt(write_ds),
        .dskWriteReqInt(write_req), .dskWriteAckInt(write_ack), .dskWriteAckExt(1'b0),
        .dskCommitDoneInt(commit_done), .dskCommitAddrInt(commit_addr)
    );
    floppy_sd_writer #(.QDEPTH_BITS(1)) writer(
        .clk(clk), .reset(!reset_n), .img_mounted(mounted), .readonly(readonly), .loader_busy(1'b0),
        .size_blocks(14'd7), .commit_ready(commit_ready), .commit_done(commit_done), .commit_addr(commit_addr),
        .fetch_req(fetch_req), .fetch_addr(fetch_addr), .fetch_ack(fetch_ack),
        .fetch_data({sdram[fetch_addr], sdram[fetch_addr+1]}),
        .sd_lba(lba), .sd_wr(sd_wr), .sd_ack(sd_ack), .sd_buff_addr(sd_addr), .sd_buff_din(sd_data), .busy(busy)
    );
    always @(posedge clk) begin
        if (disk_eject[0]) disk_in <= 0;
        if (dc.fdhd.hit) hits <= hits + 1;
        if (write_ack) begin
            if (write_ds != 2'b11) $fatal(1, "FDHD writes must use both lanes");
            {sdram[write_addr], sdram[write_addr+1]} <= write_data;
        end
        if (commit_done) begin
            if (commit_addr != (commits == 0 || commits == 4 ? 0 : TRACK_OFFSET + 512*((commits-1) % 4)))
                $fatal(1, "unexpected commit %d at byte %d", commits, commit_addr);
            commits <= commits + 1;
        end
    end
    integer word_index;
    initial forever begin
        wait(sd_wr && !sd_stall);
        @(negedge clk);
        if (lba != (blocks == 0 ? 0 : 2 + blocks)) $fatal(1, "unexpected LBA %d", lba);
        sd_ack = 1;
        for (word_index = 0; word_index < 256; word_index = word_index + 1) begin
            sd_addr = word_index;
            @(negedge clk);
            {file_bytes[512*lba+2*word_index+1], file_bytes[512*lba+2*word_index]} = sd_data;
        end
        sd_ack = 0;
        blocks = blocks + 1;
        @(negedge clk);
    end

    reg [7:0] q;
    task access(input [3:0] rs, input [7:0] value, input lower_byte);
        @(negedge clk);
        address = 24'hdfe1fe | ({20'd0, rs} << 9) | {23'd0, lower_byte};
        cpu_in = {value ^ 8'hff, value};
        as_n = 0; lds_n = !lower_byte; uds_n = lower_byte;
        #1 q = cpu_out[7:0];
        repeat (6) @(negedge clk);
        as_n = 1; lds_n = 1; uds_n = 1;
    endtask
    task swim(input [3:0] rs, input [7:0] value);
        access(rs, value, 1);
        repeat (24) @(negedge clk);
    endtask
    task command(input [2:0] code);
        swim(4, {5'b11110, code});
        swim(4, {5'b11111, code});
        swim(4, {5'b11110, code});
    endtask
    task write_byte(input [3:0] rs, input [7:0] value);
        repeat (50) @(negedge clk);
        swim(15, 0);
        while (!q[7]) swim(15, 0);
        if (q[5]) $fatal(1, "SWIM write error %h", q);
        swim(rs, value);
    endtask
    function [7:0] payload(input integer offset);
        payload = (17*offset) ^ (offset >> 2);
    endfunction
    task record_bytes(input full_sector);
        integer byte_index;
        @(negedge clk);
        // Start away from index and the end of the synthetic track.
        dc.fdhd_int.drive.pos = 2500;
        dc.fdhd_int.drive.acc = 0;
        swim(10, 0); swim(6, 8'h18); swim(7, 8'h10);
        swim(7, 8'h01); swim(6, 8'h01); swim(10, 0);
        swim(0, 0); swim(0, 0); swim(7, 8'h08);
        repeat (12) write_byte(0, 0);
        if (full_sector) begin
            repeat (3) write_byte(1, 8'ha1);
            write_byte(0, 8'hfb);
            for (byte_index = 0; byte_index < 512; byte_index = byte_index + 1)
                write_byte(0, payload(byte_index));
            write_byte(2, 0);
        end
        repeat (4) write_byte(0, 8'h4e);
        swim(6, 8'h18); swim(10, 0);
        if (q != 0) $fatal(1, "SWIM write error register %h", q);
    endtask
    integer i, p, changed;
    reg [127:0] params = 128'h3B571B97_19192F2F_1B1B1818_2E2E4118;
    task mount;
        @(negedge clk);
        disk_in = 0; image_loaded = 0; mounted = 1;
        @(negedge clk); mounted = 0;
        repeat (80) @(negedge clk);
        for (i = 0; i < IMAGE_BYTES; i = i + 1) sdram[i] = file_bytes[i];
        image_loaded = 1; disk_in = 1;
        wait(dc.fdhd_int.trk_valid);
        @(negedge clk);
    endtask
    task check_sector;
        integer cell_index, byte_index, bit_index;
        reg [47:0] sync;
        reg [7:0] data_byte;
        reg [15:0] crc;
        cell_index = 0;
        sync = 0;
        while (sync != 48'h448944894489 && cell_index < TRACK_CELLS - 515*16) begin
            sync = {sync[46:0], dc.fdhd_int.encoder.tbuf[cell_index]};
            cell_index = cell_index + 1;
        end
        if (sync != 48'h448944894489) $fatal(1, "missing remounted MFM data sync");
        crc = 16'hcdb4; // CRC after the three sync bytes
        for (byte_index = 0; byte_index < 515; byte_index = byte_index + 1) begin
            data_byte = 0;
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
                data_byte = {data_byte[6:0], dc.fdhd_int.encoder.tbuf[cell_index+1]};
                crc = (crc << 1) ^ ((crc[15] ^ data_byte[0]) ? 16'h1021 : 16'h0000);
                cell_index = cell_index + 2;
            end
            if ((byte_index == 0 && data_byte !== 8'hfb) ||
                (byte_index > 0 && byte_index <= 512 && data_byte !== payload(byte_index-1)))
                $fatal(1, "MFM data mismatch at byte %d", byte_index);
        end
        if (crc !== 0) $fatal(1, "remounted MFM sector CRC failed");
    endtask
    initial begin
        // Keep the board's unrelated peripherals out of this fixture.
        force dc._cpuReset = reset_n;
        force dc.driveSel = lower;
        force dc.SEL = 1'b1;
        for (i = 0; i < IMAGE_BYTES; i = i + 1) file_bytes[i] = 0;
        for (i = 88; i < 248; i = i + 1) file_bytes[i] = 8'hff;
        file_bytes[88] = 0;
        {file_bytes[8], file_bytes[9], file_bytes[10], file_bytes[11]} = 32'h12345678;
        file_bytes[256] = 3; file_bytes[258] = 4; file_bytes[261] = 8'h40;
        repeat (6) @(negedge clk);
        reset_n = 1;
        access(9, 0, 0);
        if (hits != 0 || q != 8'hff) $fatal(1, "upper-byte access reached SWIM");
        access(9, 0, 1);
        access(11, 0, 1);
        if (hits != 2 || dc.fdhd_enable_n != 2'b01) $fatal(1, "external select or bus strobe");
        access(10, 0, 1);
        if (hits != 3 || dc.fdhd_lower_enable_n || !dc.fdhd_enable_n[1]) $fatal(1, "lower select");
        lower = 0;
        #1 if (!dc.fdhd_lower_enable_n || !dc.fdhd_enable_n[1]) $fatal(1, "upper bay must be empty");
        lower = 1;
        reset_n = 0;
        repeat (4) @(negedge clk);
        reset_n = 1;
        swim(8, 0); swim(13, 0); swim(15, 8'h17);
        swim(14, 0); swim(12, 0); swim(13, 0);
        swim(15, 8'h57); swim(15, 8'h17); swim(15, 8'h57); swim(15, 8'h57);
        if (!dc.fdhd.ism) $fatal(1, "SWIM did not enter ISM");
        swim(6, 8'h38); swim(5, 8'h20);
        for (p = 0; p < 16; p = p + 1) swim(3, params[8*p +: 8]);
        swim(7, 8'h82);
        force dc.SEL = 1'b0;
        command(3'b010); // motor on
        force dc.SEL = 1'b1;
        command(3'b001); // MFM mode
        if (!dc.fdhd_int.drive.mfm) $fatal(1, "drive did not enter MFM mode");
        force dc.SEL = 1'b0; // head zero
        mount();
        sd_stall = 1;
        record_bytes(1);
        command(3'b111); // eject before the SD queue can drain
        if (disk_in || !busy) $fatal(1, "expected guest eject with pending writes");
        sd_stall = 0;
        wait(blocks == 4 && !busy);
        if (commits != 4 || {file_bytes[8], file_bytes[9], file_bytes[10], file_bytes[11]} != 0)
            $fatal(1, "header CRC was not cleared before flushing track");
        changed = 0;
        for (i = TRACK_OFFSET; i < IMAGE_BYTES; i = i + 1) begin
            if (file_bytes[i] !== sdram[i]) $fatal(1, "SD byte mismatch at %d", i);
            if (file_bytes[i] != 0) changed = changed + 1;
        end
        if (changed == 0) $fatal(1, "no SWIM-recorded cells persisted");
        for (i = 0; i < TRACK_OFFSET; i = i + 1)
            if (file_bytes[i] != (i == 88 ? 0 : i > 88 && i < 248 ? 255 :
                                 i == 256 ? 3 : i == 258 ? 4 : i == 261 ? 64 : 0))
                $fatal(1, "outside-track byte changed at %d", i);
        // Reload the file and compare every cell, including unchanged cells.
        readonly = 1;
        mount();
        for (i = 0; i < TRACK_CELLS; i = i + 1)
            if (dc.fdhd_int.encoder.tbuf[i] !== file_bytes[TRACK_OFFSET+i/8][7-i%8])
                $fatal(1, "remounted cell mismatch at %d", i);
        check_sector();
        record_bytes(0);
        repeat (256) @(negedge clk);
        if (commits != 4 || busy || write_req) $fatal(1, "protected media accepted a write");
        readonly = 0;
        sd_stall = 1;
        mount();
        record_bytes(0);
        wait(commits == 6 && sd_wr);
        mount();
        sd_stall = 0;
        repeat (1024) @(negedge clk);
        if (blocks != 4 || busy || commits != 6) $fatal(1, "stale write after remount");
        $display("PASS: SE SWIM bus and drive selection, HD MOOF sector CRC, eject, remount and protection");
        $finish;
    end
    initial begin #20000000; $fatal(1, "timeout"); end
endmodule

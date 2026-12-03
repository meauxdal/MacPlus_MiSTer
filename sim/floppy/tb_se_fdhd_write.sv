`timescale 1ns/1ps
module tb_se_fdhd_write #(parameter DRIVE = 0, DUAL_INTERNAL = 1);
    reg clk = 0, reset_n = 0, mounted = 0, image_loaded = 0, disk_in = 0, readonly = 0;
    always #5 clk = ~clk;
    reg [5:0] phase = 0;
    always @(posedge clk) phase <= phase + 1'b1;
    wire cep = phase[1:0] == 3;
    wire cen = phase[1:0] == 1;
    localparam OTHER = 1 - DRIVE;
    wire [1:0] read_ack;
    assign read_ack[DRIVE] = phase[5:2] == 4;
    assign read_ack[OTHER] = phase[5:2] == 12;
    reg as_n = 1, lds_n = 1, uds_n = 1, lower = 1, sel = 1;
    reg dual_internal = 0, upper_800k = 0, second_mfm = 1;
    reg hd20_mount = 0;
    reg other_inserted = 0, probe_disk = 0;
    wire [7:0] via_pa = {2'b00, sel, lower, 4'b0000};
    reg [23:0] address = 0;
    reg [15:0] cpu_in = 0;
    wire select;
    wire [15:0] cpu_out;
    wire [1:0] disk_eject, motor;
    addrDecoder decode(.configROMSize(2'b10), .scsiPresent(1'b1),
        .address(address), ._cpuAS(as_n), .memoryOverlayOn(1'b0), .selectIWM(select));

    localparam IMAGE_BYTES = 3584;
    localparam TRACK_OFFSET = 1536;
    localparam TRACK_CELLS = 16384;
    reg [7:0] sdram [0:IMAGE_BYTES-1], file_bytes [0:IMAGE_BYTES-1];
    reg [7:0] other_image [0:IMAGE_BYTES-1];
    wire [1:0][21:0] read_addr, slot_write_addr, slot_commit_addr;
    wire [1:0][15:0] slot_write_data;
    wire [1:0][1:0] slot_write_ds;
    wire [1:0] slot_write_req, slot_commit_done;
    wire [21:0] write_addr = slot_write_addr[DRIVE];
    wire [21:0] commit_addr = slot_commit_addr[DRIVE];
    wire [15:0] write_data = slot_write_data[DRIVE];
    wire [15:0] sd_data;
    wire [1:0] write_ds = slot_write_ds[DRIVE];
    wire write_req = slot_write_req[DRIVE];
    wire commit_done = slot_commit_done[DRIVE];
    wire commit_ready, fetch_req, sd_wr, busy;
    wire [21:0] fetch_addr;
    wire write_ack = write_req && phase == 6'd63;
    wire fetch_ack = fetch_req && !write_req && phase == 6'd63;
    wire [31:0] lba;
    reg sd_ack = 0, sd_stall = 0;
    reg [7:0] sd_addr = 0;
    integer commits = 0, blocks = 0, hits = 0;
    wire [7:0] read_data = read_ack[OTHER] ? other_image[read_addr[OTHER]] : sdram[read_addr[DRIVE]];
    wire [1:0] disk_present, backing_loaded, protect, write_acks, commit_readies;
    assign disk_present[DRIVE] = disk_in;
    assign disk_present[OTHER] = other_inserted;
    assign backing_loaded[DRIVE] = image_loaded;
    assign backing_loaded[OTHER] = other_inserted;
    assign protect[DRIVE] = readonly;
    assign protect[OTHER] = 1'b0;
    assign write_acks[DRIVE] = write_ack;
    assign write_acks[OTHER] = 1'b0;
    assign commit_readies[DRIVE] = commit_ready;
    assign commit_readies[OTHER] = 1'b1;
    wire target_valid = DRIVE == 0 ? dc.fdhd_int.trk_valid : dc.fdhd_second.trk_valid;
    wire other_valid = OTHER == 0 ? dc.fdhd_int.trk_valid : dc.fdhd_second.trk_valid;
    wire target_mfm = DRIVE == 0 ? dc.fdhd_int.drive.mfm : dc.fdhd_second.drive.mfm;
    wire other_recording = OTHER == 0 ? dc.fdhd_int.drive.rec : dc.fdhd_second.drive.rec;
    dataController_top dc(
        .clk32(clk), .clk8_en_p(cep), .clk8_en_n(cen), .clk16_en_p(!phase[0]),
        .machineType(1'b1), ._systemReset(reset_n), .seFDHD(1'b1),
        .dcd_img_mounted(hd20_mount), .dcd_img_size(64'd20971520), .dcd_img_readonly(1'b0),
        .fdhdDualInternal(dual_internal), .fdhdUpper800k(upper_800k),
        .cpuDataIn(cpu_in), .cpuAddrRegHi(address[12:9]), ._cpuUDS(uds_n), ._cpuLDS(lds_n), ._cpuRW(1'b1),
        .cpuDataOut(cpu_out), .selectIWM(select), .memoryDataIn({read_data, read_data}),
        .insertDisk(disk_present | {probe_disk, 1'b0}), .fdhdImageLoaded(backing_loaded | {probe_disk, 1'b0}),
        .diskEject(disk_eject), .diskMotor(motor),
        .img800k(2'b00), .mediaSides(2'b11), .diskTags(2'b00),
        .diskDC42(2'b00), .diskMFM({second_mfm, 1'b1}), .diskHD({second_mfm, 1'b1}),
        .diskMoofBytes({23'd3584, 23'd3584}), .diskMoofPeriod({23'd156672, 23'd156672}),
        .writeProtect(protect), .diskCommitReady(commit_readies),
        .dskReadAddrInt(read_addr[0]), .dskReadAckInt(read_ack[0]),
        .dskReadAddrExt(read_addr[1]), .dskReadAckExt(read_ack[1]),
        .dskWriteAddrInt(slot_write_addr[0]), .dskWriteAddrExt(slot_write_addr[1]),
        .dskWriteDataInt(slot_write_data[0]), .dskWriteDataExt(slot_write_data[1]),
        .dskWriteDsInt(slot_write_ds[0]), .dskWriteDsExt(slot_write_ds[1]),
        .dskWriteReqInt(slot_write_req[0]), .dskWriteReqExt(slot_write_req[1]),
        .dskWriteAckInt(write_acks[0]), .dskWriteAckExt(write_acks[1]),
        .dskCommitDoneInt(slot_commit_done[0]), .dskCommitDoneExt(slot_commit_done[1]),
        .dskCommitAddrInt(slot_commit_addr[0]), .dskCommitAddrExt(slot_commit_addr[1])
    );
    floppy_sd_writer #(.QDEPTH_BITS(1)) writer(
        .clk(clk), .reset(!reset_n), .img_mounted(mounted), .readonly(readonly), .loader_busy(1'b0),
        .size_blocks(14'd7), .commit_ready(commit_ready), .commit_done(commit_done), .commit_addr(commit_addr),
        .fetch_req(fetch_req), .fetch_addr(fetch_addr), .fetch_ack(fetch_ack),
        .fetch_data({sdram[fetch_addr], sdram[fetch_addr+1]}),
        .sd_lba(lba), .sd_wr(sd_wr), .sd_ack(sd_ack), .sd_buff_addr(sd_addr), .sd_buff_din(sd_data), .busy(busy)
    );
    always @(posedge clk) begin
        if (disk_eject[DRIVE]) disk_in <= 0;
        if (disk_eject[1]) probe_disk <= 0;
        if (other_inserted && (disk_eject[OTHER] || other_recording ||
                               slot_write_req[OTHER] || slot_commit_done[OTHER] || motor[OTHER]))
            $fatal(1, "drive %0d command or write leaked to slot %0d", DRIVE+1, OTHER+1);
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
    function track_bit(input integer index);
        track_bit = DRIVE == 0 ? dc.fdhd_int.encoder.tbuf[index] : dc.fdhd_second.encoder.tbuf[index];
    endfunction
    task record_bytes(input full_sector);
        integer byte_index;
        @(negedge clk);
        // Start away from index and the end of the synthetic track.
        if (DRIVE == 0) begin
            dc.fdhd_int.drive.pos = 2500;
            dc.fdhd_int.drive.acc = 0;
        end else begin
            dc.fdhd_second.drive.pos = 2500;
            dc.fdhd_second.drive.acc = 0;
        end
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
        wait(target_valid);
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
            sync = {sync[46:0], track_bit(cell_index)};
            cell_index = cell_index + 1;
        end
        if (sync != 48'h448944894489) $fatal(1, "missing remounted MFM data sync");
        crc = 16'hcdb4; // CRC after the three sync bytes
        for (byte_index = 0; byte_index < 515; byte_index = byte_index + 1) begin
            data_byte = 0;
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
                data_byte = {data_byte[6:0], track_bit(cell_index+1)};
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
        force dc.via_pa_oe = 8'h30;
        force dc.via_pa_o = via_pa;
        for (i = 0; i < IMAGE_BYTES; i = i + 1) file_bytes[i] = 0;
        for (i = 88; i < 248; i = i + 1) file_bytes[i] = 8'hff;
        file_bytes[88] = 0;
        {file_bytes[8], file_bytes[9], file_bytes[10], file_bytes[11]} = 32'h12345678;
        file_bytes[256] = 3; file_bytes[258] = 4; file_bytes[261] = 8'h40;
        for (i = 0; i < IMAGE_BYTES; i = i + 1) begin
            sdram[i] = file_bytes[i];
            other_image[i] = file_bytes[i];
        end
        repeat (6) @(negedge clk);
        reset_n = 1;
        access(9, 0, 0);
        if (hits != 0 || q != 8'hff) $fatal(1, "upper-byte access reached SWIM");
        access(9, 0, 1);
        access(11, 0, 1);
        if (hits != 2 || dc.fdhd_enable_n !== 2'b01 ||
            {dc.fdhd_second_enable_n, dc.fdhd_lower_enable_n} !== 2'b01)
            $fatal(1, "external select or bus strobe");
        lower = 0;
        #1 if (dc.fdhd_second_enable_n !== 1'b0) $fatal(1, "PA4 affected external select");
        dual_internal = 1;
        #1 if ({dc.fdhd_second_enable_n, dc.fdhd_lower_enable_n} !== 2'b11)
            $fatal(1, "external enable reached an internal bay");
        dual_internal = 0;
        lower = 1;
        access(10, 0, 1);
        if (hits != 3 || {dc.fdhd_second_enable_n, dc.fdhd_lower_enable_n} !== 2'b10)
            $fatal(1, "lower select");
        lower = 0;
        #1 if ({dc.fdhd_second_enable_n, dc.fdhd_lower_enable_n} !== 2'b11)
            $fatal(1, "external configuration must leave upper bay empty");
        dual_internal = 1;
        #1 if ({dc.fdhd_second_enable_n, dc.fdhd_lower_enable_n} !== 2'b01)
            $fatal(1, "upper PA4 select");
        lower = 1;
        #1 if ({dc.fdhd_second_enable_n, dc.fdhd_lower_enable_n} !== 2'b10)
            $fatal(1, "lower PA4 select in dual internal configuration");
        @(negedge clk); hd20_mount = 1;
        @(negedge clk); hd20_mount = 0;
        lower = 0;
        #1 if (dc.fdhd_dcd_selected || dc.fdhd_second_enable_n)
            $fatal(1, "mounted HD20 interfered with upper internal select");
        swim(11, 0); // external select, even with both internal bays configured
        if (!dc.fdhd_dcd_selected || !dc.fdhd_second_enable_n || !dc.fdhd_lower_enable_n)
            $fatal(1, "HD20 did not own the external port with two internal bays");
        dual_internal = 0;
        swim(1, 0); swim(2, 0); swim(5, 0); // DCD ID state 5
        swim(13, 0);
        if (q[7] !== 1'b0 || !dc.fdhd_second_enable_n)
            $fatal(1, "HD20 ID or external floppy isolation");
        swim(7, 0); swim(6, 0);
        if (dc.fdhd_dcd_selected || dc.fdhd_second_enable_n)
            $fatal(1, "LSTRB did not advance to the external floppy");
        swim(10, 0); swim(11, 0);
        if (!dc.fdhd_dcd_selected || !dc.fdhd_second_enable_n)
            $fatal(1, "releasing /ENBL2 did not rewind the chain");
        reset_n = 0;
        dual_internal = DUAL_INTERNAL;
        repeat (4) @(negedge clk);
        reset_n = 1;
        swim(8, 0); swim(13, 0); swim(15, 8'h17);
        swim(14, 0); swim(12, 0); swim(13, 0);
        swim(15, 8'h57); swim(15, 8'h17); swim(15, 8'h57); swim(15, 8'h57);
        if (!dc.fdhd.ism) $fatal(1, "SWIM did not enter ISM");
        swim(6, 8'h38); swim(5, 8'h20);
        for (p = 0; p < 16; p = p + 1) swim(3, params[8*p +: 8]);
        swim(7, DUAL_INTERNAL || DRIVE == 0 ? 8'h82 : 8'h84);
        if (!DUAL_INTERNAL && DRIVE == 1) begin
            if (!dc.fdhd_dcd_selected || !dc.fdhd_second_enable_n)
                $fatal(1, "HD20 lost the head of the external chain in ISM mode");
            command(3'b000); // advance before sending the external floppy a command
            if (dc.fdhd_dcd_selected || dc.fdhd_second_enable_n)
                $fatal(1, "ISM LSTRB did not select the external floppy behind the HD20");
        end
        lower = DRIVE == 0;
        if (DUAL_INTERNAL && DRIVE == 1) begin
            sel = 0;
            swim(4, 8'hf5); swim(15, 0);
            if (q[3] !== 1'b1) $fatal(1, "upper FDHD identity");
            upper_800k = 1;
            swim(15, 0);
            if (q[3] !== 1'b0) $fatal(1, "upper 800K identity");
            sel = 1;
            command(3'b001);
            if (target_mfm !== 1'b0) $fatal(1, "upper 800K entered MFM mode");
            probe_disk = 1;
            swim(4, 8'hf0); swim(15, 0);
            if (q[3] !== 1'b1 || target_valid !== 1'b0)
                $fatal(1, "upper 800K accepted MFM media");
            second_mfm = 0;
            wait(target_valid);
            swim(15, 0);
            if (q[3] !== 1'b0) $fatal(1, "upper 800K did not see GCR media");
            sel = 0;
            command(3'b111);
            swim(4, 8'hf3); swim(15, 0);
            if (probe_disk || q[3] !== 1'b0) $fatal(1, "upper 800K did not complete eject");
            upper_800k = 0;
            second_mfm = 1;
        end
        other_inserted = 1;
        sel = 0;
        command(3'b010); // motor on
        if (motor !== (2'b01 << DRIVE)) $fatal(1, "motor command did not select the target drive");
        sel = 1;
        command(3'b001); // MFM mode
        if (!target_mfm) $fatal(1, "drive did not enter MFM mode");
        sel = 0; // head zero
        mount();
        wait(other_valid);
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
            if (track_bit(i) !== file_bytes[TRACK_OFFSET+i/8][7-i%8])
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
        $display("PASS: SE SWIM slot %0d (dual internal = %0d), HD MOOF sector CRC, eject, remount and protection",
                 DRIVE+1, DUAL_INTERNAL);
        $finish;
    end
    initial begin #20000000; $fatal(1, "timeout"); end
endmodule

`timescale 1ns/1ps
module tb_rom;
    emu dut();
    reg clk = 0, downloading = 0, wr = 0, overlay = 0;
    reg [7:0] idx;
    reg [24:0] offset;
    reg [23:0] address;
    reg [2:0] model = 0;
    always #5 clk = ~clk;

    // Sparse HPS writes at boundaries, through the actual download arbiter.
    task send_word(input [24:0] pos, input [24:0] base);
        begin
            @(negedge clk);
            offset = pos;
            wr = 1;
            @(negedge clk);
            wr = 0;
            wait (dut.download_cycle && dut.dio_write);
            #1;
            if (dut.sdram_we !== 1 || dut.sdram_addr !== base + (pos >> 1)
                || dut.sdram_din !== 16'h1234)
                $fatal(1, "write %h landed at %h", pos, dut.sdram_addr);
            wait (!dut.ioctl_wait);
        end
    endtask

    task load(input [7:0] index, input integer bytes, input [24:0] base,
              input [2:0] slot, input [1:0] size);
        begin
            @(negedge clk);
            idx = index;
            downloading = 1;
            send_word(0, base);
            if (bytes == 'h100000) begin
                send_word('h21000, base);
                send_word('h28000, base);
                send_word('h7fffe, base);
                send_word('h80000, base);
            end
            send_word(bytes-2, base);
            @(negedge clk);
            downloading = 0;
            @(negedge clk);
            if ({dut.romSlot,dut.configROMSize} !== {slot,size})
                $fatal(1, "index %h length %h slot %d size %d", idx, bytes, dut.romSlot, dut.configROMSize);
        end
    endtask

    task read_rom(input [23:0] addr, input [24:0] expected);
        begin
            address = addr;
            @(negedge clk);
            while (!dut.cpuBusControl) @(negedge clk);
            if (dut._romOE !== 0 || dut.sdram_addr !== expected)
                $fatal(1, "read %h got %h expected %h", addr, dut.sdram_addr, expected);
        end
    endtask

    integer i;
    initial begin
        force dut.clk_sys = clk;
        force dut.status_model = model;
        force dut.menu_model = model;
        force dut.status_mem = 0;
        force dut.dio_download = downloading;
        force dut.dio_index = idx;
        force dut.ioctl_addr = offset;
        force dut.ioctl_data = 16'h3412;
        force dut.ioctl_write = wr;
        force dut.cpuAddr = address;
        force dut._cpuAS = 0;
        force dut._cpuRW = 1;
        force dut.memoryOverlayOn = overlay;
        dut.ac0.busCycle = 0;
        dut.ac0.busPhase = 0;
        dut.ac0.extra_slot_count = 0;
        repeat (5) @(negedge clk);
        force dut.status_twiggy = 1;
        load(0, 'h20000, 'h600000, 0, 1);
        read_rom('h400000, 'h600000);
        address = 'h420000; #1;
        if (dut.selectROM !== 0) $fatal(1, "stock Plus SCSI probe");
        load(1, 'h10000, 'h700000, 4, 0);
        read_rom('h410000, 'h700000);
        load('h41, 'h20000, 'h700000, 4, 1);
        read_rom('h49fffe, 'h70ffff);
        load(1, 'h21000, 'h700000, 0, 1);
        model = 2;
        load('h80, 'h10000, 'h680000, 2, 0);
        read_rom('h4ffffe, 'h687fff);
        // April 1983 Macintosh Hardware Memory Map, sections 5, 7 and 8.
        // Exercise the prototype candidate with the regular 128K straps.
        model = 3;
        #1;
        if (dut.twiggy !== 0 || dut.status_menumask[5] !== 0)
            $fatal(1, "Stock 128K must keep Sony but allow drive selection");
        load(1, 'h10000, 'h700000, 4, 0);
        if (dut.twiggy !== 1) $fatal(1, "128K Twiggy selection");
        force dut.status_twiggy = 0;
        #1;
        if (dut.twiggy !== 0) $fatal(1, "Custom ROM without Twiggy selection");
        force dut.status_twiggy = 1;
        // Mount metadata is retained but hidden from the wrong mechanism.
        force dut.img_mounted = 0;
        force dut.ldr_int_done = 1;
        force dut.ldr_int_size = 871424;
        force dut.ldr_int_dc42 = 1;
        force dut.ldr_int_tags = 1;
        force dut.ldr_int_is_moof = 0;
        @(negedge clk);
        force dut.ldr_int_done = 0;
        if (dut.dsk_int_ins !== 1) $fatal(1, "Twiggy insertion");
        force dut.status_twiggy = 0;
        #1;
        if (dut.dsk_int_ins !== 0) $fatal(1, "Twiggy mounted as Sony");
        force dut.status_twiggy = 1;
        if ({dut.configRAMSize, dut.machineType, dut.scsiPresent} !== 4'b0000)
            $fatal(1, "128K model straps");
        overlay = 1;
        read_rom('h000000, 'h700000);
        read_rom('h000004, 'h700002);
        overlay = 0;
        read_rom('h400000, 'h700000);
        read_rom('h40fffe, 'h707fff);
        for (i=0; i<16; i=i+1) begin
            address = 'hdfe1ff + (i << 9); #1;
            if ({dut.selectIWM, dut.selectVIA, dut.selectROM} !== 3'b100)
                $fatal(1, "IWM decode %h", address);
            address = 'hefe1fe + (i << 9); #1;
            if ({dut.selectIWM, dut.selectVIA, dut.selectROM} !== 3'b010)
                $fatal(1, "VIA decode %h", address);
        end
        for (i=0; i<5; i=i+1) if (i != 1) begin
            model = i;
            load('h41, 'h100000, 'h700000, 4, 3);
            read_rom('h400000, 'h700000);
            if (dut.twiggy !== 0 || dut.status_menumask[5] !== (i != 3))
                $fatal(1, "Twiggy guard on model %d", i);
            read_rom('h421000, 'h710800);
            read_rom('h428000, 'h714000);
            read_rom('h47fffe, 'h73ffff);
            read_rom('h480000, 'h740000);
            read_rom('h4ffffe, 'h77ffff);
            overlay = 1;
            read_rom('h0ffffe, 'h77ffff);
            overlay = 0;
            address = 'hc00000; #1;
            if (dut.selectIWM !== 1) $fatal(1, "Plus IWM mirror");
            address = 'h580000; #1;
            if (dut.selectSCSI !== (i == 0)) $fatal(1, "SCSI selection");
        end
        // Simulate reset release on a different model, then return to 512Ke.
        model = 0;
        force dut.n_reset = 1;
        @(negedge clk);
        read_rom('h400000, 'h600000);
        model = 4;
        read_rom('h400000, 'h600000);
        force dut.n_reset = 0;
        model = 1;
        load('h40, 'h40000, 'h640000, 1, 2);
        load(1, 'h100000, 'h700000, 1, 2);
        read_rom('h4ffffe, 'h65ffff);
        address = 'hc00000; #1;
        if (dut.selectIWM !== 0) $fatal(1, "SE IWM decode");
        model = 5;
        load('hc0, 'h40000, 'h6c0000, 3, 2);
        load(1, 'h40000, 'h700000, 4, 2);
        read_rom('h4ffffe, 'h71ffff);
        $display("PASS ROM downloads, mapping, overlay, SCSI and IWM");
        $finish;
    end
    initial #50000 $fatal(1, "ROM test timeout");
endmodule

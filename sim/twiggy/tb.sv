// Prototype ROM boot probe. Model RAM, raster and idle SCC/RTC/keyboard.
module tb;
    bit clk;
    always #1 clk = !clk;
    integer n = 0;
    always @(posedge clk) n <= n + 1;
    wire reset = n < 64, p = n[1:0] == 3, m = n[1:0] == 1;
    wire vb = n % (1408*370) >= 1408*28;
    wire [23:1] a;
    wire [23:0] addr = {a,1'b0};
    wire [2:0] fc;
    wire asn, rw, lds, uds, hold, vma, rise, fall, irq;
    wire vpa = fc != 7 && (asn || addr[23:21] != 7);
    wire ram, rom, iw, via, scc;
    wire [15:0] dout, idata;
    wire [7:0] vd, pa, oe;
    wire [7:0] pins = ~oe | pa;
    wire overlay = pins[4];
    wire [3:0] regno = addr[12:9];
    reg [15:0] mem[0:65535], r[0:32767];
    initial $readmemh("rom.hex", r);
    wire [15:0] din = rom ? r[a[15:1]] : ram ? mem[a[16:1]] :
                      iw ? idata : via ? {vd,8'hef} : scc ? 16'h04ef : 16'hffff;

    addrDecoder dec(.configROMSize(2'b00), .scsiPresent(1'b0), .address(addr),
        ._cpuAS(asn), .memoryOverlayOn(overlay), .selectRAM(ram), .selectROM(rom),
        .selectSCC(scc), .selectIWM(iw), .selectVIA(via));
    cpu_wait w(clk,p,1'b1,1'b0,vb,n%1408==7,asn,ram,rom,1'b0,iw,scc,,,hold);
    fx68k cpu(.clk(clk), .extReset(reset), .pwrUp(reset), .enPhi1(p), .enPhi2(m),
        .eRWn(rw), .ASn(asn), .LDSn(lds), .UDSn(uds), .E_div(1'b0),
        .DTACKn(asn || !vpa || hold), .VPAn(vpa), .VMAn(vma),
        .E_PosClkEn(fall), .E_NegClkEn(rise), .FC0(fc[0]), .FC1(fc[1]), .FC2(fc[2]),
        .HALTn(1'b1), .BERRn(1'b1), .BRn(1'b1), .BGACKn(1'b1),
        .IPL0n(!irq), .IPL1n(1'b1), .IPL2n(1'b1), .iEdb(din), .oEdb(dout), .eab(a));
    via6522 v(.clock(clk), .rising(rise), .falling(fall), .reset(reset),
        .addr(regno), .wen(via && !vma && !rw), .ren(via && !vma && rw),
        .data_in(dout[15:8]), .data_out(vd), .port_a_o(pa), .port_a_t(oe),
        .port_a_i({1'b1,pins[6:0]}), .port_b_i({1'b1,n%1408<1024,6'h3f}),
        .ca1_i(vb), .ca2_i(1'b1), .cb1_i(1'b1), .cb2_i(1'b1), .irq(irq));
    wire [21:0] disk_addr;
    wire [8:0] pwm;
    wire [15:0] sound_index = (pins[3] ? 16'hfe80 : 16'hd080) + n / 1408 % 370;
    disk_pwm_duty duty(.clk(clk), .sample_en(n[5:0] == 6'd35),
        .sample(mem[sound_index][5:0]), .duty_index(pwm));
    bit mounted;
    reg [7:0] image[0:891847];
    initial begin
        mounted = $test$plusargs("disk");
        if (mounted) $readmemh("disk.hex", image);
    end
    iwm d(.twiggy(1'b1), .disk_pwm(pwm), .dskReadAddrInt(disk_addr),
        .dskReadData(image[disk_addr]), .dskReadAckInt(n[5:2] == 2),.clk(clk), .cep(p), .cen(m), .cen16(n[0]), .turbo(1'b0), ._reset(!reset),
        .selectIWM(iw), ._cpuRW(rw), ._cpuLDS(lds), .dataIn(dout), .cpuAddrRegHi(regno),
        .SEL(pins[5]), .driveSel(1'b1), .dataOut(idata), .insertDisk({1'b0,mounted}), .img800k(0),
        .drive800k(0), .mediaSides(0), .moof(0), .diskTags(0), .dcdPresent(0),
        .writeProtect(2'b11));

    bit prev = 1, old_overlay = 1;
    integer count = 0, events = 0;
    reg [23:0] pc;
    bit boot_seen;
    reg [15:0] boot_word;
    always @(posedge clk) begin
        prev <= asn;
        old_overlay <= overlay;
        if (old_overlay != overlay) $display("%d overlay=%b pc=%h",n,overlay,pc);
        if (ram && !rw) begin
            if (!lds) mem[a[16:1]][7:0] <= dout[7:0];
            if (!uds) mem[a[16:1]][15:8] <= dout[15:8];
        end
        if (!asn && prev && fc[1:0] == 2) pc <= addr;
        if (via && !vma && fall && events < 11) begin
            $display("%d VIA pc=%h reg=%h rw=%b data=%h",n,pc,regno,rw,rw ? vd : dout[15:8]);
            events <= events + 1;
        end
        if (iw && prev) begin
            if (count < 45 || count % 10000 == 0 || (regno == 9 && count < 200000))
            $display("%d IWM pc=%h reg=%h rw=%b data=%h mode=%h sel=%b ph=%b",n,pc,regno,rw,
                rw ? idata[7:0] : dout[7:0],d.iwmMode,pins[5],{d.lstrb,d.ca2,d.ca1,d.ca0});
            count <= count + 1;
            if (count == 0 && (addr != 24'hdff1fe || !rw || lds))
                $fatal(1,"Unexpected first IWM access");
            if (count == 7) begin
                if (d.iwmMode != 5'h1f) $fatal(1,"Mode was not set");
                $display("PASS prototype ROM initialized IWM");
                if (!mounted && !$test$plusargs("probe")) $finish;
            end
            if (count == 14 && (overlay || regno != 14 || !rw || !pins[5] ||
                                !d.ca0 || d.ca2 || !d.diskEnableInt || idata[7] != mounted))
                $fatal(1,"Incorrect internal Twiggy sense read");
            if (mounted && count == 16 && (regno != 14 || !idata[7] || !d.ca2))
                $fatal(1,"Missing write protection after phase 2 toggle");
            if (!mounted && count == 15) begin
                if (regno != 8 || !rw) $fatal(1,"ROM did not take empty-drive branch");
                $display("PASS ROM sensed empty Twiggy and disabled motor");
                $finish;
            end
        end
        // At $40059A the ROM compares "LK" through (A1)+, then calls
        // the boot code one word past the signature via the stack.
        if (mounted && ram && rw && prev && !overlay && din == 16'h4c4b &&
            pc >= 24'h40059a && pc < 24'h4005aa) begin
            $display("%d ROM checking boot signature at %h",n,addr);
            boot_seen <= 1;
            boot_word <= a[16:1];
        end
        if (n%2000000 == 0 || (n > 110000000 && n%500000 == 0))
            $display("%d pc=%h addr=%h pwm=%d pos=%d irq=%b",n,pc,addr,pwm,d.twiggyInt.position,irq);
        if (mounted && ram && rw && prev && !overlay && fc[1:0] == 2 &&
            boot_seen && a[16:1] == boot_word + 16'd1) begin
            for (integer j=0; j<256; j++)
                if (mem[boot_word+j] != {image[435712+2*j],image[435713+2*j]})
                    $fatal(1,"Boot block mismatch word %d",j);
            $display("PASS CPU fetched block 851 in RAM at %h",addr);
            $finish;
        end
        if (n == 25000000 && count < 8) $fatal(1,"No IWM initialization");
        if (n == (mounted ? 185000000 : 80000000)) $fatal(1,"Drive trace limit");
    end
endmodule

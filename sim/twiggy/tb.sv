// No-disk boot probe. Model RAM, raster and idle SCC/RTC/keyboard.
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
    iwm d(.clk(clk), .cep(p), .cen(m), .cen16(n[0]), .turbo(1'b0), ._reset(!reset),
        .selectIWM(iw), ._cpuRW(rw), ._cpuLDS(lds), .dataIn(dout), .cpuAddrRegHi(regno),
        .SEL(pins[5]), .driveSel(1'b1), .dataOut(idata), .insertDisk(0), .img800k(0),
        .drive800k(0), .mediaSides(0), .moof(0), .diskTags(0), .dcdPresent(0));

    // Isolate drive sense from the Sony read stream in the testbench only.
`ifdef LISA_TWIGGY
    wire twig_sense;
    twiggy_mechanism mechanism(.clk(clk), .reset(reset),
        .selected(d.diskEnableInt && !d.selectExternalDrive),
        .side(pins[5]), .inserted(1'b0), .protected_disk(1'b1), .button(1'b0),
        .ph({d.lstrb,d.ca2,d.ca1,d.ca0}), .sense(twig_sense));
    always_comb force d.senseInt = twig_sense;
`endif
    bit prev = 1, old_overlay = 1;
    integer count = 0, events = 0;
    reg [23:0] pc;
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
            $display("%d IWM pc=%h reg=%h rw=%b data=%h mode=%h sel=%b ph=%b",n,pc,regno,rw,
                rw ? idata[7:0] : dout[7:0],d.iwmMode,pins[5],{d.lstrb,d.ca2,d.ca1,d.ca0});
            count <= count + 1;
            if (count == 0 && (addr != 24'hdff1fe || !rw || lds))
                $fatal(1,"Unexpected first IWM access");
            if (count == 7) begin
                if (d.iwmMode != 5'h1f) $fatal(1,"Mode was not set");
                $display("PASS prototype ROM initialized IWM");
                if (!$test$plusargs("probe")) $finish;
            end
            if (count == 14 && (overlay || regno != 14 || !rw || !pins[5] ||
                                !d.ca0 || d.ca2 || !d.diskEnableInt || idata[7]))
                $fatal(1,"Expected empty internal Twiggy sense read");
            if (count == 15) begin
                if (regno != 8 || !rw) $fatal(1,"ROM did not take empty-drive branch");
                $display("PASS ROM sensed empty Twiggy and disabled motor");
                $finish;
            end
        end
        if (n%5000000 == 0) $display("%d pc=%h addr=%h",n,pc,addr);
        if (n == 25000000 && count < 8) $fatal(1,"No IWM initialization");
        if (n == 80000000) $fatal(1,"Drive trace limit");
    end
endmodule

// Address and data reads through unmodified Twiggy.ROM, fx68k and IWM.
// Fixture starts after track calibration with PA5 low and a ready disk.
module sector;
    bit clk;
    always #1 clk = !clk;
    integer n = 0;
    wire reset = n < 64, p = n[1:0] == 3, m = n[1:0] == 1;
    wire [23:1] a;
    wire [23:0] addr = {a,1'b0};
    wire asn, rw, lds, uds, hold;
    wire ram = addr[23:17] == 0, rom = addr[23:16] == 8'h40;
    wire iw = addr[23:20] == 13;
    wire [15:0] dout, idata;
    reg [15:0] mem[0:65535], r[0:32767];
    reg [7:0] media[0:523];
    initial begin
        $readmemh("rom.hex", r);
        // Poison destination memory, including the all-zero boot tags.
        for (integer i=0; i<6; i++) mem['h17e+i] = 'ha5a5;
        for (integer i=0; i<256; i++) mem['h1000+i] = 'ha5a5;
        $readmemh("stub.hex", mem);
        $readmemh("sector.hex", media);
    end
    wire [15:0] din = rom ? r[a[15:1]] : ram ? mem[a[16:1]] : iw ? idata : 16'hffff;
    wire [21:0] da;
    localparam integer DATA = 851*512, TAG = 871424+851*12;
    wire [7:0] disk = (da >= TAG && da < TAG+12) ? media[da-TAG] :
                      (da >= DATA && da < DATA+512) ? media[da-DATA+12] : 0;

    cpu_wait w(clk,p,1'b1,1'b0,n%520960>=39424,n%1408==7,asn,ram,rom,1'b0,iw,1'b0,,,hold);
    fx68k cpu(.clk(clk), .extReset(reset), .pwrUp(reset), .enPhi1(p), .enPhi2(m),
        .eRWn(rw), .ASn(asn), .LDSn(lds), .UDSn(uds), .E_div(1'b0),
        .DTACKn(asn || addr[23:21]==7 || hold), .VPAn(addr[23:21]!=7),
        .HALTn(1'b1), .BERRn(1'b1), .BRn(1'b1), .BGACKn(1'b1),
        .IPL0n(1'b1), .IPL1n(1'b1), .IPL2n(1'b1), .iEdb(din), .oEdb(dout), .eab(a));
    iwm d(.clk(clk), .cep(p), .cen(m), .cen16(n[0]), .turbo(1'b0), ._reset(!reset),
        .selectIWM(iw&&!asn), ._cpuRW(rw), ._cpuLDS(lds), .dataIn(dout), .cpuAddrRegHi(addr[12:9]),
        .SEL(1'b0), .driveSel(1'b1), .dataOut(idata), .insertDisk(2'b01), .img800k(0),
        .twiggy(1'b1), .disk_pwm(9'd100), .dskReadAddrInt(da), .dskReadData(disk),
        .dskReadAckInt(n[5:2]==2), .writeProtect(3), .drive800k(0), .mediaSides(0),
        .moof(0), .diskTags(0), .dcdPresent(0));

    always @(posedge clk) begin
        n <= n + 1;
        if (!reset && !asn && ram && !rw) begin
            if (!lds) mem[a[16:1]][7:0] <= dout[7:0];
            if (!uds) mem[a[16:1]][15:8] <= dout[15:8];
            if (addr == 'h810) begin
                // Address search returns its remaining count on success or
                // a negative error. Data read requires a zero result.
                if (mem['h400][15] || mem['h401] != 'h40 || mem['h402][7:0] != 0 || dout != 0)
                    $fatal(1,"ROM status %h track/side %h sector %h data result %h",
                        mem['h400],mem['h401],mem['h402],dout);
                for (integer i=0; i<6; i++)
                    if (mem['h17e+i] !== {media[2*i],media[2*i+1]})
                        $fatal(1,"tag word %d mismatch %h", i, mem['h17e+i]);
                for (integer i=0; i<256; i++)
                    if (mem['h1000+i] !== {media[12+2*i],media[13+2*i]})
                        $fatal(1,"word %d mismatch %h", i, mem['h1000+i]);
                $display("PASS ROM header, checksum, 12 tag bytes and 512 data bytes from DC42 block 851");
                $finish;
            end
        end
        if (n == 1000000) $fatal(1,"timeout addr=%h mode=%h",addr,d.iwmMode);
    end
endmodule

`timescale 1ns/1ps
module tb_iwm_moof_bounds;
    reg clk=0, active=0;
    always #5 clk=~clk;
    reg [7:0] image [0:2047];
    wire [21:0] addr;
    floppy_moof dut(.clk(clk),.cep(1'b1),.rst(!active),.active(active),
        .image_bytes(23'd2048),.spinning(1'b1),.track(7'd0),.side(1'b0),
        .addr(addr),.rdAck(1'b1),.rdData(addr<2048 ? image[addr] : 8'd0),
        .writing(1'b0),.wrCell(1'b0),.wrBit(1'b0),.wrAck(1'b0));
    task check(input bit valid_track);
        active=0;
        repeat (4) @(negedge clk);
        active=1;
        repeat (120) @(negedge clk);
        if (dut.state !== (valid_track ? 5'd11 : 5'd12))
            $fatal(1,"unexpected IWM descriptor result, state=%d",dut.state);
    endtask
    integer i;
    initial begin
        for(i=0;i<2048;i=i+1) image[i]=0;
        image[24]=16; image[256]=3; image[258]=1; image[260]=16;
        image[1536]=8'hff; image[1537]=8'hff;
        check(1);
        image[257]=32; check(0);
        image[257]=0; image[258]=0; check(0);
        image[258]=1; image[263]=1; check(0);
        image[263]=0; image[256]=4; check(0);
        image[256]=3; image[88]=8'hff; check(0);
        $display("PASS: IWM valid, blank, full-width and allocation/file bounds");
        $finish;
    end
endmodule

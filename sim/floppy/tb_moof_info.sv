`timescale 1ns/1ps
module tb_moof_info;
    reg clk=0, reset=1, mounted=0;
    always #5 clk=~clk;
    reg [7:0] image [0:2047];
    wire [31:0] lba;
    wire rd, wr_req, done, moof, hd, readonly;
    wire [22:0] period;
    wire [63:0] loaded_size;
    reg ack=0, buff_wr=0;
    reg [7:0] buff_addr=0;
    reg [15:0] buff_data=0;
    floppy_loader dut(.clk_sys(clk),.reset(reset),.img_mounted(mounted),
        .img_size(64'd2048),.img_readonly(1'b0),.sd_lba(lba),.sd_rd(rd),.sd_ack(ack),
        .sd_buff_addr(buff_addr),.sd_buff_dout(buff_data),.sd_buff_wr(buff_wr),
        .wr_req(wr_req),.wr_ack(wr_req),.done(done),.loaded_size(loaded_size),
        .readonly_latched(readonly),.is_moof(moof),.is_moof_hd(hd),.moof_period(period));
    integer word_index;
    initial forever begin
        wait(rd);
        @(negedge clk); ack=1;
        for(word_index=0;word_index<256;word_index=word_index+1) begin
            @(negedge clk);
            buff_addr=word_index;
            buff_data={image[512*lba+2*word_index+1],image[512*lba+2*word_index]};
            buff_wr=1;
        end
        @(negedge clk); buff_wr=0; ack=0;
        @(negedge clk);
    end
    task mount;
        @(negedge clk); mounted=1;
        @(negedge clk); mounted=0;
        wait(done);
        @(negedge clk);
    endtask
    integer i;
    initial begin
        for(i=0;i<2048;i=i+1) image[i]=0;
        {image[0],image[1],image[2],image[3]}="MOOF";
        {image[4],image[5],image[6],image[7]}=32'hff0a0d0a;
        {image[12],image[13],image[14],image[15]}="INFO";
        {image[80],image[81],image[82],image[83]}="TMAP";
        {image[248],image[249],image[250],image[251]}="TRKS";
        image[20]=1; image[21]=3;
        repeat(4) @(negedge clk); reset=0;
        mount;
        if(!moof || !hd || readonly || period!=156672) $fatal(1,"HD timing fallback or writable media failed");
        image[21]=2; image[22]=2;
        mount;
        if(!moof || hd || !readonly || period!=313344) $fatal(1,"GCR timing or INFO protection failed");
        image[24]=12; mount;
        if(period!=235008) $fatal(1,"explicit INFO timing ignored");
        image[20]=2; mount;
        if(moof || loaded_size!=0) $fatal(1,"unsupported INFO version accepted");
        image[20]=1; image[80]=0; mount;
        if(moof || loaded_size!=0) $fatal(1,"missing TMAP accepted");
        $display("PASS: MOOF INFO version, chunks, timing and write protection");
        $finish;
    end
    initial begin #20000000; $fatal(1,"timeout"); end
endmodule

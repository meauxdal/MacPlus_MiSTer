// Icarus: compile with rtl/floppy_loader.v and rtl/dc42_header.v.
// Default cases limit SD traffic to the header block. +image=PATH streams
// one complete tagged Twiggy DC42 and checks every SDRAM write.
`timescale 1ns/1ps
module tb_twiggy_loader;
    reg clk=0, reset=1, mounted=0, twiggy=0;
    always #5 clk=~clk;
    reg [7:0] image [0:892927];
    reg [63:0] size;
    wire [31:0] lba;
    wire rd, wr_req, done, moof, dc42, tags, readonly;
    wire [21:0] address;
    wire [15:0] data;
    wire [63:0] loaded_size;
    reg ack=0, buff_wr=0;
    reg [7:0] buff_addr=0;
    reg [15:0] buff_data=0;
    floppy_loader dut(.clk_sys(clk),.reset(reset),.twiggy(twiggy),.img_mounted(mounted),
        .img_size(size),.img_readonly(1'b0),.sd_lba(lba),.sd_rd(rd),.sd_ack(ack),
        .sd_buff_addr(buff_addr),.sd_buff_dout(buff_data),.sd_buff_wr(buff_wr),
        .wr_addr(address),.wr_data(data),.wr_req(wr_req),.wr_ack(wr_req),
        .done(done),.loaded_size(loaded_size),.readonly_latched(readonly),
        .is_moof(moof),.is_dc42(dc42),.has_tags(tags));

    integer word_index, offset;
    initial forever begin
        wait(rd);
        @(negedge clk); ack=1;
        for(word_index=0;word_index<256;word_index=word_index+1) begin
            @(negedge clk);
            buff_addr=word_index;
            offset=512*lba+2*word_index;
            buff_data={image[offset+1],image[offset]};
            buff_wr=1;
        end
        @(negedge clk); ack=0; buff_wr=0;
    end

    integer written;
    always @(posedge clk) if (wr_req) begin
        if (address !== written[21:0] ||
            data !== {image[written],image[written+1]})
            $fatal(1,"Incorrect SDRAM transfer at byte %0d", written);
        written=written+2;
    end

    task mount(input mode, input [63:0] bytes, input short_test,
               input [63:0] expected, input expect_dc42);
        begin
            @(negedge clk);
            twiggy=mode; size=bytes; mounted=1; written=0;
            @(negedge clk);
            mounted=0; twiggy=!mode; // mode must have been sampled at mount
            wait(rd);
            if(short_test) force dut.nsect=14'd1;
            wait(done);
            if(short_test) release dut.nsect;
            if(written != (short_test ? 512 : (bytes+511)/512*512) ||
               loaded_size !== expected || dc42 !== expect_dc42 ||
               tags !== expect_dc42 || moof !== 0 ||
               readonly !== (mode ? dut.dc42_valid : expect_dc42))
                $fatal(1,"mode %b size %d result %d DC42 %b tags %b RO %b",
                       mode,bytes,loaded_size,dc42,tags,readonly);
        end
    endtask

    integer f, length;
    string path;
    initial begin
        repeat(3) @(negedge clk);
        reset=0;
        image[0]=22;
        {image[64],image[65],image[66],image[67]}=32'd871424;
        {image[68],image[69],image[70],image[71]}=32'd20424;
        {image[80],image[81],image[82],image[83]}=32'h54010100;
        mount(1,892928,1,871424,1);
        mount(1,891932,1,871424,1);
        mount(0,892928,1,892928,0); // ordinary slot ignores Twiggy header
        mount(1,891931,1,0,0);
        image[81]=0;
        mount(1,892928,1,0,0);
        image[81]=1; image[71]=0;
        mount(1,892928,1,0,0);
        {image[64],image[65],image[66],image[67]}=32'd409600;
        {image[68],image[69],image[70],image[71]}=32'd9600;
        {image[80],image[81]}=16'h0002;
        mount(1,419284,1,0,0);
        mount(0,419284,1,409600,1);
        if($value$plusargs("image=%s",path)) begin
            f=$fopen(path,"rb");
            if(!f) $fatal(1,"Cannot open %s",path);
            length=$fread(image,f);
            if($fgetc(f)!=-1) $fatal(1,"Oversize image");
            $fclose(f);
            mount(1,length,0,871424,1);
            $display("Checked all %0d image bytes",length);
        end
        $display("PASS Twiggy DC42 geometry, gating, read-only and SDRAM order");
        $finish;
    end
    initial #30000000 $fatal(1,"timeout");
endmodule

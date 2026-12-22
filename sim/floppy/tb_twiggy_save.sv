`timescale 1ns/1ps
// Twiggy save control in front of the real SD writer: which blocks reach the
// card, when, and with what data.
module tb_twiggy_save;
    reg clk = 0, reset = 1, mounted = 0, readonly = 0, save = 0, autosave = 0;
    reg commit = 0;
    reg [10:0] block = 0;
    always #5 clk = ~clk;

    wire ready, flush, unsaved, busy, fetch_req, sd_wr;
    wire [10:0] flush_block;
    wire [21:0] fetch_addr;
    wire [31:0] sd_lba;
    wire [15:0] din;
    reg fetch_ack = 0, sd_ack = 0;
    reg [7:0] buff = 0;

    // Each block holds one value, standing in for the SDRAM image.
    reg [15:0] ram [0:2047];
    reg [15:0] card [0:2047];
    integer writes = 0, i, mark;

    twiggy_save #(.QUIET_BITS(6)) dut(.clk(clk), .reset(reset),
        .img_mounted(mounted), .readonly(readonly), .save(save),
        .autosave(autosave), .commit(commit), .commit_block(block),
        .ready(ready), .flush(flush), .flush_block(flush_block),
        .unsaved(unsaved));
    floppy_sd_writer #(.ACK_TIMEOUT_BITS(12)) writer(.clk(clk), .reset(reset),
        .img_mounted(mounted), .commit_ready(ready), .commit_done(flush),
        .commit_addr({2'd0, flush_block, 9'd0}), .readonly(readonly),
        .loader_busy(1'b0), .size_blocks(14'd1742), .fetch_addr(fetch_addr),
        .fetch_req(fetch_req), .fetch_ack(fetch_ack),
        .fetch_data(ram[fetch_addr[19:9]]), .sd_lba(sd_lba), .sd_wr(sd_wr),
        .sd_ack(sd_ack), .sd_buff_addr(buff), .sd_buff_din(din), .busy(busy));

    always @(posedge clk) fetch_ack <= fetch_req && !fetch_ack;

    always begin
        @(negedge clk);
        if (sd_wr) begin
            repeat (20) @(negedge clk);
            sd_ack = 1;
            repeat (4) @(negedge clk);
            card[sd_lba] = {din[7:0], din[15:8]};
            writes = writes + 1;
            sd_ack = 0;
            repeat (4) @(negedge clk);
        end
    end

    task put(input [10:0] b, input [15:0] value);
        begin
            @(negedge clk);
            ram[b] = value;
            block = b;
            commit = 1;
            @(negedge clk);
            commit = 0;
        end
    endtask
    task press;
        begin
            @(negedge clk) save = 1;
            repeat (3) @(negedge clk);
            save = 0;
        end
    endtask
    task settle;
        begin
            repeat (200) @(negedge clk);
            while ((unsaved && (autosave || dut.want || dut.state != 1))
                   || busy) @(negedge clk);
            repeat (50) @(negedge clk);
        end
    endtask
    task mount;
        begin
            @(negedge clk) mounted = 1;
            @(negedge clk) mounted = 0;
            repeat (2100) @(negedge clk);
        end
    endtask
    task expect_writes(input integer n, input [255:0] what);
        begin
            if (writes - mark !== n)
                $fatal(1, "%0s: %0d writes, expected %0d", what,
                       writes - mark, n);
            mark = writes;
        end
    endtask

    initial begin
        for (i = 0; i < 2048; i = i + 1) begin ram[i] = 0; card[i] = 0; end
        mark = 0;
        repeat (4) @(negedge clk);
        reset = 0;
        mount;
        if (unsaved) $fatal(1, "unsaved after mount");
        press; settle; expect_writes(0, "nothing to save");

        put(0, 'h1111); put(1741, 'h2222); put(500, 'h3333); put(500, 'h4444);
        settle;
        expect_writes(0, "RAM only");
        if (!unsaved) $fatal(1, "changes not reported");
        press; settle; expect_writes(3, "manual save");
        if (unsaved || card[0] !== 'h1111 || card[1741] !== 'h2222
            || card[500] !== 'h4444) $fatal(1, "manual save data");
        put(7, 'h7777); settle;
        expect_writes(0, "save is one-shot");
        press; settle; expect_writes(1, "second save");

        // Every block, past the writer's queue depth, with changes mid-pass.
        for (i = 0; i < 1742; i = i + 1) put(i, i ^ 'h5a5a);
        press;
        wait (writes > mark + 100);
        put(3, 'hbeef); put(1700, 'hcafe);
        settle;
        if (!unsaved) $fatal(1, "late change lost");
        press; settle;
        if (unsaved) $fatal(1, "still unsaved");
        for (i = 0; i < 1742; i = i + 1)
            if (card[i] !== ram[i]) $fatal(1, "block %0d stale", i);
        mark = writes;

        // Mounting drops changes; a locked file never gets any.
        put(9, 'h9999); mount;
        if (unsaved) $fatal(1, "mount kept changes");
        press; settle; expect_writes(0, "after mount");
        readonly = 1; put(9, 'h9999); press; autosave = 1; settle;
        if (unsaved) $fatal(1, "locked file offers a save");
        expect_writes(0, "locked file");
        autosave = 0; readonly = 0; mount;

        // Turning autosave on also writes what was pending.
        put(10, 'haaaa); settle; expect_writes(0, "before autosave");
        autosave = 1; settle; expect_writes(1, "autosave pending");
        put(11, 'hbbbb); settle; expect_writes(1, "autosave");
        if (card[10] !== 'haaaa || card[11] !== 'hbbbb)
            $fatal(1, "autosave data");
        $display("PASS Twiggy manual save and autosave");
        $finish;
    end
    initial #100000000 $fatal(1, "timeout");
endmodule

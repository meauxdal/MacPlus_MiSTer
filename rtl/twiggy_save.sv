// Holds back Twiggy writes until the user saves. Remembers which image blocks
// changed in SDRAM and hands them to floppy_sd_writer on a save request, or as
// they come with autosave on. Mounting an image forgets them.
module twiggy_save #(
    parameter QUIET_BITS = 24      // idle time before a pass, ~0.5 s
) (
    input wire clk, reset,
    input wire img_mounted,
    input wire readonly,
    input wire save,               // rising edge = save once
    input wire autosave,
    input wire commit,             // one clock per block changed in SDRAM
    input wire [10:0] commit_block,
    input wire ready,              // SD writer takes another block
    output reg flush,
    output reg [10:0] flush_block,
    output wire unsaved
);
    localparam CLEAR = 0, IDLE = 1, READ = 2, CHECK = 3;
    reg [1:0] state = CLEAR;
    reg [10:0] at = 0;
    reg changed = 0, want = 0, old_save = 0;
    reg [QUIET_BITS-1:0] quiet = 0;

    // One write port: a new change wins and the scan waits a clock.
    reg dirty [0:2047];
    reg q;
    wire take = state == CHECK && q && ready && !commit;
    wire we = commit || take || state == CLEAR;
    wire [10:0] wa = state != CLEAR && commit ? commit_block : at;
    always @(posedge clk) begin
        if (we) dirty[wa] <= state != CLEAR && commit;
        q <= dirty[at];
    end

    assign unsaved = !readonly && (changed || state[1]);

    always @(posedge clk) begin
        old_save <= save;
        flush <= 0;
        if (commit) quiet <= 0;
        else if (!(&quiet)) quiet <= quiet + 1'd1;

        if (reset || img_mounted) begin
            state <= CLEAR;
            at <= 0;
            changed <= 0;
            want <= 0;
        end else begin
            case (state)
                CLEAR: begin
                    at <= at + 11'd1;
                    if (&at) state <= IDLE;
                end
                // Between writes, so a save does not split a file update.
                IDLE: if (changed && (want || autosave) && !readonly && &quiet) begin
                    state <= READ;
                    changed <= 0;
                    want <= 0;
                end
                READ: state <= CHECK;
                CHECK: if (!q || take) begin
                    flush <= take;
                    flush_block <= at;
                    at <= at + 11'd1;
                    state <= &at ? IDLE : READ;
                end
            endcase
            if (commit && state != CLEAR) changed <= 1;
            if (save && !old_save && changed && !readonly) want <= 1;
        end
    end
endmodule

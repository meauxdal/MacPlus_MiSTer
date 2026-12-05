// Centered vertical filter on the CRT-only progressive capture stream.
// Every mode delays one row; the last row drains during vertical blanking.
// Two row histories share synchronous RAM with explicit write forwarding.
// Edges convolve into black guardbands (0 fed to the missing tap), per
// Apple US 5,005,011; histories never cross frames.
// mode is synchronous to clk and latched on the input frame marker.
// Adaptive mode (3) keeps the 1-2-1 baseline but sharpens to 1-4-1 where a
// repeating vertical pattern is detected (title-bar stripes, 1px strokes):
// the US 5,005,011 adaptive-sharpen half. Detection is a luma extremum in
// the 3-tap window that also holds, at the same level, in the previous
// column; it drives one kernel choice for all three channels. The column
// check rejects period-2 dither (the 50% desktop checkerboard flips every
// pixel), which a vertical window alone cannot tell from a 1px line.
module tv_deflicker (
    input wire clk, reset, ce, de, line_start, frame_start,
    input wire [9:0] width,
    input wire [8:0] height,
    input wire [23:0] rgb,
    input wire [1:0] mode, // 0 Off, 1 Mild (1:6:1), 2 Strong (1:2:1), 3 Adaptive
    output reg out_de=0, out_line=0, out_frame=0,
    output reg [23:0] out_rgb=0,
    output reg [9:0] out_width=0,
    output reg [8:0] out_height=0,
    output wire out_reset
);
(* ramstyle="M10K, no_rw_check" *) reg [47:0] rows [0:639];
reg [47:0] row_q;
reg [23:0] below_q=0;
reg [9:0] addr_q=0;
reg write_q=0, pending=0, first_q=0, flush_q=0;
reg line_q=0, frame_q=0;
reg active=0, flushing=0, abort_frame=0;
reg [9:0] x=0, flush_x=0;
reg [8:0] y=0;
reg [1:0] frame_mode=0;
wire geometry_ok=width!=0 && width<=640 && height!=0 && height<=480;
wire start=ce && de && frame_start;
wire [9:0] input_x=line_start ? 10'd0 : x;
wire [8:0] input_y=line_start ? y+9'd1 : y;
wire malformed=width!=out_width || height!=out_height ||
               (de && ((line_start && (x!=out_width || input_y>=out_height)) ||
                       (!line_start && x>=out_width))) ||
               (!de && x!=out_width);
// Keep one synchronous read port for block RAM inference.
wire [9:0] row_read_addr=start ? 10'd0 : flushing ? flush_x : input_x;
wire row_read=ce && !reset && (start || (flushing && !de) ||
                              (active && de && !malformed));
wire [47:0] row_write_data={below_q,row_q[47:24]};
reg [47:0] ram_q;
reg forward_q=0;
reg [47:0] forwarded_q=0;
always @(posedge clk) if (row_read) begin
    ram_q<=rows[row_read_addr];
    forward_q<=write_q && addr_q==row_read_addr;
    forwarded_q<=row_write_data;
end
always @* row_q=forward_q ? forwarded_q : ram_q;
// Forward when a narrow source revisits the column during its write.
// Keep both RAM ports separate from reset/control logic for M10K inference.
always @(posedge clk)
    if (write_q && !reset) rows[addr_q]<=row_write_data;
wire [23:0] center=row_q[47:24];
wire [23:0] above=first_q ? 24'd0 : row_q[23:0];
wire [23:0] below=flush_q ? 24'd0 : below_q;
function automatic [7:0] blend(input [7:0] a,c,b, input [1:0] strength);
    begin
        if (strength==0) blend=c;                          // Off: pass center
        else if (strength==1) begin                        // Mild: 1-6-1/8, rounded
            blend=8'(({3'd0,a}+({3'd0,c}<<2)+({3'd0,c}<<1)+{3'd0,b}+11'd4)>>3);
        end else if (strength==2) begin                    // Strong: 1-2-1/4, truncate
            blend=8'(({3'd0,a}+({3'd0,c}<<1)+{3'd0,b})>>2);
        end else begin                                     // Sharp: 1-4-1/6, truncate
            // (sum*683)>>12 == floor(sum/6) exactly for sum in 0..1530
            // (683/4096 overshoots 1/6 by <0.13, never crossing an integer).
            // The product needs 21 bits; widen before multiplying, since
            // the cast makes its operand self-determined (11 bits -> 0).
            blend=8'(((22'(a)+(22'(c)<<2)+22'(b))*22'd683)>>12);
        end
    end
endfunction
// Luma proxy (r+2g+b)/4 for the pattern detector; one choice per pixel.
function automatic [7:0] luma(input [7:0] r,g,bl);
    luma=8'(({3'd0,r}+({3'd0,g}<<1)+{3'd0,bl})>>2);
endfunction
function automatic [7:0] absdiff(input [7:0] p,q);
    absdiff=p>=q ? p-q : q-p;
endfunction
// Pattern detector: center a luma extremum with like neighbours -> sharpen.
localparam [7:0] EDGE_TH=8'd64; // min |center-neighbour| to count as an edge
localparam [7:0] FLAT_TH=8'd48; // max |above-below| for the neighbours to match
wire [7:0] luma_a=luma(above[23:16],above[15:8],above[7:0]);
wire [7:0] luma_c=luma(center[23:16],center[15:8],center[7:0]);
wire [7:0] luma_b=luma(below[23:16],below[15:8],below[7:0]);
wire vext=absdiff(luma_c,luma_a)>=EDGE_TH && absdiff(luma_c,luma_b)>=EDGE_TH &&
          absdiff(luma_a,luma_b)<=FLAT_TH;
// Horizontal check against the previous output column (causal: a right
// neighbour would cost a pixel of output delay). A stripe is horizontally
// uniform, so the left column must also be a vertical extremum at a matching
// luma; a checkerboard alternates and fails. The first column of a line has
// no left neighbour and is not sharpened, nor is the left end of a stroke.
reg [7:0] prev_luma=0;
reg prev_vext=0;
wire stripe=vext && prev_vext && !line_q && absdiff(luma_c,prev_luma)<=FLAT_TH;
// Adaptive mode (3) picks 1-4-1 at stripes, 1-2-1 elsewhere; others pass through.
wire [1:0] kern=(frame_mode!=2'd3) ? frame_mode : (stripe ? 2'd3 : 2'd2);
assign out_reset=reset || abort_frame;
always @(posedge clk) begin
    write_q<=0;
    if (reset) begin
        active<=0; flushing<=0; pending<=0; abort_frame<=0;
        out_de<=0; out_line<=0; out_frame<=0;
    end else if (ce) begin
        abort_frame<=0;
        out_de<=pending; out_line<=pending && line_q; out_frame<=pending && frame_q;
        out_rgb<={blend(above[23:16],center[23:16],below[23:16],kern),
                  blend(above[15:8],center[15:8],below[15:8],kern),
                  blend(above[7:0],center[7:0],below[7:0],kern)};
        if (pending) begin
            prev_luma<=luma_c; prev_vext<=vext;
        end
        pending<=0;
        if (start) begin
            // Abort an unfinished old image before accepting a new one.
            abort_frame<=active || flushing || pending || !geometry_ok || !line_start;
            active<=geometry_ok && line_start && !(width==1 && height==1);
            flushing<=geometry_ok && line_start && width==1 && height==1; flush_x<=0;
            out_width<=width; out_height<=height; frame_mode<=mode;
            x<=1; y<=0;
            addr_q<=0; below_q<=rgb;
            write_q<=geometry_ok && line_start;
        end else if (flushing) begin
            if (de) begin
                abort_frame<=1; flushing<=0; out_de<=0;
            end else begin
                addr_q<=flush_x;
                pending<=1; flush_q<=1; first_q<=out_height==1;
                line_q<=flush_x==0; frame_q<=out_height==1 && flush_x==0;
                if (flush_x==out_width-1'b1) flushing<=0;
                else flush_x<=flush_x+1'b1;
            end
        end else if (active) begin
            if (malformed) begin
                abort_frame<=1; active<=0; out_de<=0;
            end else if (de) begin
                addr_q<=input_x; below_q<=rgb; write_q<=1;
                x<=input_x+1'b1; y<=input_y;
                pending<=input_y!=0; first_q<=input_y==1; flush_q<=0;
                line_q<=line_start; frame_q<=line_start && input_y==1;
                if (input_y==out_height-1'b1 && input_x==out_width-1'b1) begin
                    active<=0; flushing<=1; flush_x<=0;
                end
            end
        end
    end
end
endmodule

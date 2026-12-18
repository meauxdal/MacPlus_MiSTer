// Read-only Twiggy 6-and-2 encoder. Adapted from Apple-Lisa_MiSTer
// sony_gcr_encoder.sv and MacPlus_MiSTer floppy_track_encoder.v.
// The serializer consumes one code on advance. Offset addresses the next
// source byte in the order seen by the checksum (12 tags, then 512 data).
module twiggy_encoder (
    input wire clk, reset, advance,
    input wire side,
    input wire [5:0] track,
    input wire [4:0] spt,
    input wire [7:0] data,
    output reg [4:0] sector,
    output reg [9:0] offset,
    output reg [7:0] code,
    output wire sync
);
    // Standard Apple GCR translation, index zero at the right.
    localparam [511:0] GCR = {
        64'hfffefdfcfbfaf9f7, 64'hf6f5f4f3f2efeeed,
        64'hecebeae9e7e6e5df, 64'hdedddcdbdad9d7d6,
        64'hd3cfcecdcbbfbebd, 64'hbcbbbab9b7b6b5b4,
        64'hb3b2afaeadacaba7, 64'ha69f9e9d9b9a9796
    };
    function automatic [7:0] gcr(input [5:0] value);
        gcr = GCR[{value,3'b000} +: 8];
    endfunction

    reg [9:0] pos;
    reg [7:0] c1, c2, c3;
    reg [7:0] x, y, z;
    reg carry;
    wire [5:0] address_sum = track ^ {1'b0, sector} ^ {5'b0, side} ^ 6'd1;
    wire [4:0] half = (spt + 5'd1) >> 1;
    assign sync = pos < 56 || (pos >= 66 && pos < 71);

    // Payload codes 75..773 comprise 174 groups of four and a final
    // three-code group. The first code of each group packs the high bits.
    wire [1:0] phase = pos[1:0] + 2'd1;
    reg [5:0] nibble;
    always @* begin
        case (phase)
            0: nibble = {x[7:6], y[7:6], z[7:6]};
            1: nibble = x[5:0];
            2: nibble = y[5:0];
            3: nibble = z[5:0];
        endcase
        case (pos)
            56,71: code = 8'hd5;
            57,65,72,779: code = 8'haa;
            58: code = 8'h96;
            59: code = gcr(track);
            60,74: code = gcr({1'b0,sector});
            61: code = gcr({5'b0,side});
            62: code = gcr(6'h01);
            63: code = gcr(address_sum);
            64,778: code = 8'hde;
            73: code = 8'had;
            774: code = gcr({c3[7:6], c2[7:6], c1[7:6]});
            775: code = gcr(c3[5:0]);
            776: code = gcr(c2[5:0]);
            777: code = gcr(c1[5:0]);
            default: code = pos >= 75 && pos <= 773 ? gcr(nibble) : 8'hff;
        endcase
    end

    // Capture input on phases 0..2. Transform one phase later so a new
    // group can replace the old one as each low six-bit code is consumed.
    reg [7:0] sample;
    always @(posedge clk) begin
        if (reset) begin
            pos <= 0;
            sector <= 0;
            offset <= 0;
        end else if (advance) begin
            pos <= pos + 10'd1;
            if (pos == 781) begin
                pos <= 0;
                offset <= 0;
                // Alternate halves, e.g. 0,11,1,12,...,10,21.
                if (sector < half)
                    sector <= sector + half == spt ? 5'd0 : sector + half;
                else
                    sector <= sector - half + 5'd1 == half ? 5'd0 : sector - half + 5'd1;
            end
            if (pos == 70) begin
                c1 <= 0;
                c2 <= 0;
                c3 <= 0;
            end
            if (pos >= 71 && pos <= 768 && phase != 3) begin
                sample <= data;
                offset <= offset + 10'd1;
            end
            if (pos >= 72 && pos <= 769) begin
                case (phase)
                    1: begin
                        c1 <= {c1[6:0], c1[7]};
                        {carry,c3} <= {1'b0,c3} + {1'b0,sample} + {8'd0,c1[7]};
                        x <= sample ^ {c1[6:0], c1[7]};
                    end
                    2: begin
                        {carry,c2} <= {1'b0,c2} + {1'b0,sample} + {8'd0,carry};
                        y <= sample ^ c3;
                    end
                    3: begin
                        c1 <= c1 + sample + {7'd0,carry};
                        z <= sample ^ c2;
                    end
                    default: ;
                endcase
            end
            if (pos == 770) z <= 0;
        end
    end
endmodule

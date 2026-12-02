module fdhd_media_gate (
	input seFDHD,
	input [1:0] mediaDS,
	input [1:0] mediaSS,
	input [1:0] mediaMFM,
	input [1:0] mediaHD,
	output [1:0] insertDisk,
	output [1:0] diskMFM,
	output [1:0] diskHD
);
	assign diskMFM = mediaMFM & {2{seFDHD}};
	assign diskHD = mediaHD & diskMFM;
	assign insertDisk = mediaDS | mediaSS | diskMFM;
endmodule

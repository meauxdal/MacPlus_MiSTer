`timescale 1ns/1ps

module tb_fdhd_support;
	reg [2:0] model;
	reg [23:0] address;
	reg cpu_as_n;
	reg memory_overlay_on;
	wire [1:0] config_rom_size;
	wire se_fdhd;
	wire select_iwm, select_swim;
	reg [1:0] media_ds, media_ss, media_mfm, media_hd;
	wire [1:0] insert_disk, fdhd_mfm, fdhd_hd;

	mac_model model_config (
		.model(model),
		.mem_big(1'b0),
		.configROMSize(config_rom_size),
		.configRAMSize(),
		.machineType(),
		.romSlot(),
		.drive800k(),
		.ramSoldered(),
		.scsiPresent(),
		.seFDHD(se_fdhd)
	);

	addrDecoder decoder (
		.configROMSize(config_rom_size),
		.scsiPresent(1'b0),
		.seFDHD(se_fdhd),
		.address(address),
		._cpuAS(cpu_as_n),
		.memoryOverlayOn(memory_overlay_on),
		.selectRAM(),
		.selectROM(),
		.selectSCSI(),
		.selectSCC(),
		.selectIWM(select_iwm),
		.selectSWIM(select_swim),
		.selectVIA(),
		.selectSEOverlay()
	);

	fdhd_media_gate media_gate (
		.seFDHD(se_fdhd),
		.mediaDS(media_ds),
		.mediaSS(media_ss),
		.mediaMFM(media_mfm),
		.mediaHD(media_hd),
		.insertDisk(insert_disk),
		.diskMFM(fdhd_mfm),
		.diskHD(fdhd_hd)
	);

	task check_decode;
		input [23:0] test_address;
		input expected_iwm;
		input expected_swim;
		begin
			address = test_address;
			#1;
			if (select_iwm !== expected_iwm || select_swim !== expected_swim) begin
				$display("FAIL address=%h model=%0d IWM=%b SWIM=%b",
				         address, model, select_iwm, select_swim);
				$finish(1);
			end
		end
	endtask

	task check_media;
		input [1:0] expected_insert;
		input [1:0] expected_mfm;
		input [1:0] expected_hd;
		begin
			#1;
			if (insert_disk !== expected_insert ||
			    fdhd_mfm !== expected_mfm ||
			    fdhd_hd !== expected_hd) begin
				$display("FAIL model=%0d insert=%b MFM=%b HD=%b",
				         model, insert_disk, fdhd_mfm, fdhd_hd);
				$finish(1);
			end
		end
	endtask

	initial begin
		memory_overlay_on = 1'b0;
		cpu_as_n = 1'b0;
		media_ds = 2'b00;
		media_ss = 2'b00;
		media_mfm = 2'b11;
		media_hd = 2'b10;

		model = 3'd5;
		check_media(2'b11, 2'b11, 2'b10);
		media_mfm = 2'b00;
		check_media(2'b00, 2'b00, 2'b00);
		media_mfm = 2'b11;
		check_decode(24'hF15FFF, 1'b0, 1'b0);
		check_decode(24'hF16000, 1'b0, 1'b1);
		check_decode(24'hF17FFF, 1'b0, 1'b1);
		check_decode(24'hF18000, 1'b0, 1'b0);
		check_decode(24'hC00000, 1'b0, 1'b0);
		check_decode(24'hD00000, 1'b0, 1'b0);

		model = 3'd1;
		check_media(2'b00, 2'b00, 2'b00);
		check_decode(24'hF16000, 1'b0, 1'b0);
		check_decode(24'hD00000, 1'b1, 1'b0);

		model = 3'd0;
		media_ds = 2'b01;
		media_ss = 2'b10;
		check_media(2'b11, 2'b00, 2'b00);
		check_decode(24'hF16000, 1'b0, 1'b0);
		check_decode(24'hC00000, 1'b1, 1'b0);

		model = 3'd5;
		cpu_as_n = 1'b1;
		check_decode(24'hF16000, 1'b0, 1'b0);

		$display("PASS tb_fdhd_support");
		$finish;
	end
endmodule

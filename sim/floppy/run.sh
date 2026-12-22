#!/bin/sh
set -eu
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
iverilog -g2012 -s tb_moof_info -o "$out/info" sim/floppy/tb_moof_info.sv rtl/floppy_loader.v rtl/dc42_header.v
vvp "$out/info"
iverilog -g2012 -s tb_twiggy_loader -o "$out/twiggy_loader" sim/floppy/tb_twiggy_loader.sv rtl/floppy_loader.v rtl/dc42_header.v
vvp "$out/twiggy_loader"
iverilog -g2012 -s tb_twiggy_drive -o "$out/twiggy_drive" sim/twiggy/tb_twiggy_drive.sv rtl/twiggy_drive.sv rtl/twiggy_writer.sv rtl/twiggy_encoder.sv
vvp "$out/twiggy_drive"
iverilog -g2012 -s tb_twiggy_save -o "$out/twiggy_save" sim/floppy/tb_twiggy_save.sv rtl/twiggy_save.sv rtl/floppy_sd_writer.v
vvp "$out/twiggy_save"

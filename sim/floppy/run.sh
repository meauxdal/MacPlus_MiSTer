#!/bin/sh
set -eu
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
iverilog -g2012 -s tb_fdhd_cell_drive -o "$out/cell" sim/floppy/tb_fdhd_cell_drive.sv rtl/fdhd_cell_drive.sv rtl/se30_fdhd.v rtl/se30_flp_encoder.v rtl/se30_flp_decoder.v
vvp "$out/cell"
iverilog -g2012 -s tb_iwm_moof_bounds -o "$out/iwm" sim/floppy/tb_iwm_moof_bounds.sv rtl/floppy_moof.v
vvp "$out/iwm"
iverilog -g2012 -s tb_moof_info -o "$out/info" sim/floppy/tb_moof_info.sv rtl/floppy_loader.v rtl/dc42_header.v
vvp "$out/info"
compile_board() {
    top=$1
    shift
    iverilog -g2012 -i -I rtl -s "$top" "$@" -o "$out/$top" "sim/floppy/$top.sv" \
        rtl/addrDecoder.v rtl/dataController_top.sv rtl/se30_swim.v rtl/fdhd_cell_drive.sv \
        rtl/se30_fdhd.v rtl/se30_flp_encoder.v rtl/se30_flp_decoder.v rtl/floppy_sd_writer.v \
        rtl/dcd.v rtl/dcd_link.v rtl/dcd_disk.v rtl/scsi.v
}
board() {
    compile_board tb_se_fdhd_write -Ptb_se_fdhd_write.DRIVE="$1" -Ptb_se_fdhd_write.DUAL_INTERNAL="$2"
    vvp "$out/tb_se_fdhd_write"
}
compile_board tb_se_fdhd_read
vvp "$out/tb_se_fdhd_read" +bus
vvp "$out/tb_se_fdhd_read"
vvp "$out/tb_se_fdhd_read" +mfm
board 0 1 # lower internal
board 1 1 # upper internal
board 1 0 # external

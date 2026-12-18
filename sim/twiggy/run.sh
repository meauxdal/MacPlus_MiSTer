#!/bin/sh
set -eu
out=$1
probe=${3:-}
romdir=$2
lisa=${4:-}
set --
if [ "$probe" = +probe ]; then
    test -f "$lisa" || { echo "Supply path to Lisa rtl/sony_drive.sv"; exit 1; }
    set -- -DLISA_TWIGGY "$lisa"
fi
mkdir -p "$out"
python3 sim/twiggy/prepare.py "$romdir" "$out/rom.hex"
cp rtl/fx68k/*.mem "$out/"
ghdl synth --std=08 -fsynopsys --out=verilog rtl/via6522.vhd -e via6522 >"$out/via.v"
timeout 60 verilator --binary --timing -j 6 -Wno-fatal -Wno-BLKANDNBLK -Wno-UNOPTFLAT --top tb --Mdir "$out/obj" -Irtl sim/twiggy/tb.sv "$@" "$out/via.v" rtl/fx68k/*.sv rtl/cpu_wait.v rtl/addrDecoder.v rtl/iwm.v rtl/floppy*.v rtl/dcd.v rtl/scsi.v >"$out/build.log" 2>&1 || { grep %Error "$out/build.log" | head; exit 1; }
cd "$out"
if [ "$probe" = +probe ]; then
    timeout 90 ./obj/Vtb +probe
else
    timeout 35 ./obj/Vtb
fi

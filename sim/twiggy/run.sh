#!/bin/sh
set -eu
out=$1
romdir=$2
probe=${3:-}
mkdir -p "$out"
python3 sim/twiggy/prepare.py "$romdir" "$out/rom.hex"
if [ "$probe" = +disk ]; then
    python3 sim/twiggy/inspect_disk.py "$4"
    python3 -c 'from pathlib import Path
import sys
Path(sys.argv[2]).write_text(Path(sys.argv[1]).read_bytes()[84:891932].hex("\n",1)+"\n")' "$4" "$out/disk.hex"
fi
cp rtl/fx68k/*.mem "$out/"
ghdl synth --std=08 -fsynopsys --out=verilog rtl/via6522.vhd -e via6522 >"$out/via.v"
timeout 60 verilator --binary --timing -j 6 -Wno-fatal -Wno-BLKANDNBLK -Wno-UNOPTFLAT --top tb --Mdir "$out/obj" -Irtl \
    sim/twiggy/tb.sv "$out/via.v" rtl/fx68k/*.sv rtl/cpu_wait.v rtl/addrDecoder.v rtl/iwm.v \
    rtl/floppy*.v rtl/twiggy*.sv rtl/disk_pwm_duty.v rtl/dcd.v rtl/scsi.v >"$out/build.log" 2>&1 || {
    grep %Error "$out/build.log" | head
    exit 1
}
cd "$out"
case "$probe" in
    +probe) timeout 115 ./obj/Vtb +probe ;;
    +disk) timeout 255 stdbuf -oL ./obj/Vtb +disk ;;
    "") timeout 35 ./obj/Vtb ;;
    *) exit 2 ;;
esac

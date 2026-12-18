#!/bin/sh
# From the repository root, sh sim/twiggy/sector.sh ROMDIR IMAGE.dc42
set -eu
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
python3 sim/twiggy/prepare.py "$1" "$out/rom.hex"
python3 sim/twiggy/sector.py "$2" "$out"
cp rtl/fx68k/*.mem "$out/"
timeout 30 verilator --binary --timing -j 6 -Wno-fatal -Wno-BLKANDNBLK -Wno-UNOPTFLAT \
    --top sector --Mdir "$out/obj" -Irtl sim/twiggy/sector.sv rtl/fx68k/*.sv \
    rtl/cpu_wait.v rtl/iwm.v rtl/twiggy*.sv rtl/floppy*.v rtl/dcd.v rtl/scsi.v \
    >"$out/build.log" 2>&1 || { tail -20 "$out/build.log"; exit 1; }
(cd "$out" && timeout 5 ./obj/Vsector)

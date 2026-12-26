#!/bin/sh
set -eu
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
printf '%s\n' '`define BUILD_DATE "test"' > "$out/build_id.v"
# Exercise the real emu download logic and bus decoder without the vendor IP.
for variant in STANDARD MACTWIGGY MAC_TV525; do
    echo "$variant"
    iverilog -g2012 -i -D"$variant" -I"$out" -Irtl -s tb_rom -o "$out/test" sim/rom/tb_rom.sv \
        MacPlus.sv rtl/mac_model.v rtl/addrController_top.v rtl/addrDecoder.v rtl/videoTimer.v
    vvp "$out/test"
done

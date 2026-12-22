# Twiggy Macintosh read path

Build MacTwiggy.qpf. It defines MACTWIGGY, which fixes the model to the 128K, makes the internal drive a Twiggy and reads the 128K ROM from boot0.rom (slot 0). Mount the disk **after** the ROM download. The regular MacPlus.qpf build has no Twiggy drive.

## Reproducing the tests

Run from the repository root on Linux with Icarus, Python 3, GHDL with
synthesis, Verilator 5 and a C++ toolchain. Point ROMDIR to the four
16 KiB dumps HIGH0B.BIN, LOW0B.BIN, HIGH1B.BIN and LOW1B.BIN. Set
IMAGES to the directory of original DC42 dumps. Keep these assets and
temporary simulation files outside version control.

```sh
sh sim/rom/run.sh
sh sim/floppy/run.sh
python3 sim/twiggy/inspect_disk.py "$IMAGES"/*.dc42
sh sim/twiggy/sector.sh "$ROMDIR" "$IMAGES/MacWrite-2Bad.dc42"
sh sim/twiggy/sector.sh "$ROMDIR" "$IMAGES/MacPaint 0.5-1bad.dc42"

out=$(mktemp -d)
iverilog -g2012 -s tb_twiggy_loader -o "$out/loader" \
    sim/floppy/tb_twiggy_loader.sv rtl/floppy_loader.v rtl/dc42_header.v
vvp "$out/loader" "+image=$IMAGES/MacWrite-2Bad.dc42"
sh sim/twiggy/run.sh "$out" "$ROMDIR" +probe
sh sim/twiggy/run.sh "$out" "$ROMDIR" +disk "$IMAGES/MacWrite-2Bad.dc42"
```

The ROM suite checks custom downloads, menu gating, insertion and bus
decoding in both video configurations. See Smith and Howard,
[Macintosh Hardware Memory Map](https://bitsavers.org/pdf/apple/mac/prototypes/1983_Twiggy/Macintosh_Hardware_Memory_Map_19830413.pdf)
(13 April 1983), sections 5, 7 and 8. The floppy suite includes header
validation and a pin-level test of all 92 tracks. The optional loader
test checks every input byte at the SDRAM write port.

The short sector test executes the original address and data routines
at $401D3A and $401DF8 via a RAM caller. It starts on track 0 with
PA5 low and tests the IWM, checksum, 12 tag bytes and 512 data bytes.
The unmodified ROM is identified by [Mini vMac's inventory](https://www.gryphel.com/c/mac68k/)
as Twiggy.ROM (MD5 4f28b54a2c6d699b596a1e6072a57f58).

The reset simulation uses fx68k, cpu_wait, addrDecoder, a synthesized
VIA, the Mac IWM, disk PWM and the internal Twiggy drive. RAM, raster,
idle peripherals and disk memory are modeled. The PC column is the
last program fetch. Without options the test stops after IWM mode
$1F initialization. The +probe test checks the empty-drive branch at
$4022AE. The +disk test starts with media inserted and checks whether
the ROM transfers control to the boot block after reading it into RAM.
With MacWrite-2Bad.dc42 the ROM checked LK at $010000 and fx68k
fetched the instruction at $010002. All 512 bytes in RAM matched
physical block 851. This test stops before loading an application.

## Media and mechanics

The mechanism and 6-and-2 encoder follow Apple-Lisa_MiSTer f904fd8.
The Mac driver reads presence with PA5 and PH0 high. It samples twice
across a PH2 toggle. On the read path PA5 low selects header side 1.
After calibration the carriage starts near the CAL switch on side 1
track 0. The heads move in opposite track order. Eight steps move one
track. The tach signal approximates a linear response to disk PWM.
The serial stream uses fixed 16-clock cells in mode $1F.

All five preserved images use format $5401, 871424 bytes of data,
20424 bytes of tags and 996 trailing bytes. The loader also accepts
unpadded dumps. It keeps the header in SDRAM and the top level adds
84 to drive byte addresses. Both checksums match even for the files
marked bad. Checksums cannot recover unreadable sectors. MacWrite and
MacPaint have LK at physical block 851 and $D2D7 at 853. The patched
MacWrite image changes data and tags at blocks 850 and 1039, MacPaint
at 906. Neither changes block 851. Preserve the original side order.

The disk is always writable. rtl/twiggy_save.sv marks changed blocks and passes them to the SD writer on Save disk to SD, or continuously with Autosave, after about half a second without writes; `sim/floppy/run.sh` covers it. rtl/twiggy_writer.sv decodes data fields from the write stream, copies tags and data into the image and marks both SD blocks of each region (the DC42 header offsets every sector by 84 bytes); header writes, and so formatting, are ignored. `$4022AE` reads write protect with PH0, PH2 and SEL high. The mechanism models carriage eject, with the physical eject button tied inactive. Use the OSD to replace media. Hardware timing still requires separate verification.

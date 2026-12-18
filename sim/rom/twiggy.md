# Twiggy Macintosh feasibility

Start with the 128K model, 68000 at 8 MHz and Load ROM. Keep the Sony
path as the default. An experimental Advanced internal-drive choice can
be latched on reset for the 128K model once we have a working read path.
Require an explicit 64 KiB custom ROM for that choice. A stock ROM and
a prototype ROM have the same length, so size cannot select the drive.

## What works today

Run `sh sim/rom/run.sh` with Icarus. Both configurations exercise sparse
custom downloads, reset vector mapping, the ends of the ROM and all 16
IWM and VIA chip selects on the 128K model. These are forced bus accesses.
They establish neither register semantics nor execution of prototype code.
See Smith and Howard, [Macintosh Hardware Memory Map](https://bitsavers.org/pdf/apple/mac/prototypes/1983_Twiggy/Macintosh_Hardware_Memory_Map_19830413.pdf)
(13 April 1983), sections 5, 7 and 8. The map predates the ROMs.

## Reproducing the ROM probe

From the repository root on Linux, use Python 3, GHDL with synthesis,
Verilator 5 and a C++ toolchain. Point ROMDIR to the four 16 KiB dump
files HIGH0B.BIN, LOW0B.BIN, HIGH1B.BIN and LOW1B.BIN. Keep the ROM,
generated hex files and disk images private and outside version control.

```sh
out=$(mktemp -d)
sh sim/twiggy/run.sh "$out" "$ROMDIR"
sh sim/twiggy/run.sh "$out" "$ROMDIR" +probe "$LISA/rtl/sony_drive.sv"
python3 sim/twiggy/inspect_disk.py "$IMAGES"/*.dc42
```

The short test interleaves the chips, verifies the Twiggy.ROM digest and
executes from reset ($40002A) until the IWM mode write and readback.
The long test adds the Lisa mechanism from f904fd8. Only the internal
sense wire is overridden in simulation. Both tests run fx68k, cpu_wait,
addrDecoder, the synthesized VIA and the Mac IWM. RAM, raster and idle
peripherals are modeled. The PC column is the last program fetch and
can lead the instruction being executed. Neither test mounts media.

The ROM sets mode $1F following a 41-frame startup sound loop. After
memory tests it releases the overlay and calls the probe at $4022AE.
With PA5 and PH0 high, the driver reads status bit 7. On the stock Sony
model it reads high and the ROM toggles PH2 for a second sample. The
Lisa mechanism selects disk presence here, and the empty drive returned $3F.
The ROM disabled the motor and skipped the PH2 toggle.

## Disk observations

All five preserved pre-release images use format $5401, 871424 bytes of
data, 20424 bytes of tags and 996 trailing bytes. Both checksums match
even for the files marked bad. Checksums validate the container and
cannot recover unreadable sectors. MacWrite and MacPaint have LK at
block 851 and $D2D7 at 853. The patched MacWrite image changes data and
tags at blocks 850 and 1039, MacPaint at 906. Neither changes block 851.
NewFinder&System1.7 lacks these signatures. Use MacWrite for the first
read test and preserve the side order until the driver confirms it.

## Remaining bring-up gates

1. Trace a disk-present read using the same ROM. Verify PH2 behavior,
   track calibration and side order against the first requested sector.
2. Reuse the Lisa drive at Apple-Lisa_MiSTer f904fd8 as a reference.
   In rtl/sony_drive.sv inspect twiggy_mechanism, timing track and
   851-sector side offsets. Compare rtl/sony_gcr_encoder.sv address marks,
   tags, checksums and cell timing with the Mac driver. Lisa's tagged
   layout totals 84 + 1702 * (512 + 12) = 891932 bytes. Lisa also accepts
   892928-byte padded dumps. Confirm actual lengths from the header. Mac
   rtl/dc42_header.v currently accepts neither that data nor tag length.
   Gate new media handling in rtl/floppy_loader.v by drive selection.
   In rtl/iwm.v switch internal sense and read transitions independently
   since senseInt currently derives from readDataInt[7]. Keep the Mac IWM,
   external port and HD20 routing. Verify phase stepping, head select,
   motor PWM and eject against the trace before importing Lisa behavior.
3. Keep the image read-only. Compare a decoded boot sector and its tags
   byte for byte, then test a side change and boot to the application.
   Check stock Sony reads, MOOF and ROM switching with Twiggy disabled.
   Defer writes and additional models until these checks pass.

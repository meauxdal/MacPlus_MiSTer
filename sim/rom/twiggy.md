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

## Bring-up gates

1. Identify the ROM against the [Mini vMac inventory](https://www.gryphel.com/c/mac68k/).
   Prefer Twiggy.ROM (MD5 4f28b54a2c6d699b596a1e6072a57f58).
   Keep Twiggy43.ROM (665d3ca849e969fdf1173b45a48499ba) separate.
   Do not repair the first longword. Run unmodified code with no disk,
   tracing the reset PC, overlay release, VIA PA5, IWM mode, phase writes
   and sense reads. Locate the first repeated poll or exception before
   changing hardware. A disk prompt or a repeatable drive poll is enough
   to start testing the mechanism.
2. Inspect an original MacWrite DC42 dump, retaining tags and original
   side order. Compare logical blocks 0 and 851, boot signatures, volume
   metadata and tag IDs against the ROM's first requested track and side.
   A [preservation report](https://forum.winworldpc.com/discussion/8081/software-spotlight-twiggy-macos)
   suggests a displaced boot block. Test the mapping without rewriting
   the dump. Distinguish original images from emulator conversions.
3. Reuse the Lisa drive at Apple-Lisa_MiSTer f904fd8 as a reference.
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
4. Keep the image read-only. Compare a decoded boot sector and its tags
   byte for byte, then test a side change and boot to the application.
   Check stock Sony reads, MOOF and ROM switching with Twiggy disabled.
   Defer writes and additional models until these checks pass.

# Macintosh Plus for the [MiSTer Board](https://github.com/MiSTer-devel/Main_MiSTer/wiki)

This is a port of the [Plus Too core](https://github.com/mist-devel/mist-binaries/tree/master/cores/plus_too) from MiST which is the port of the [Plus Too project](http://www.bigmessowires.com/plus-too/).

I've tried to optimize the code by converting to synchronous style and fixing some glitches and instabilities.

## Usage

* Copy the [*.rbf](https://github.com/MiSTer-devel/MacPlus_MiSTer/tree/master/releases) onto the root of SD card
* Copy [boot0.rom & boot1.rom](https://github.com/MiSTer-devel/MacPlus_MiSTer/tree/master/releases) (Plus and SE ROM files) to MacPlus folder
* To use the 128K or 512K models, also copy [boot2.rom](https://github.com/MiSTer-devel/MacPlus_MiSTer/tree/master/releases) (64K ROM file) to MacPlus folder
* Copy disk images in dsk format (e.g. Disk605.dsk) to MacPlus folder

After a few seconds, the floppy disk icon should appear. Open the on-screen display using the F12 key and select the a disk image. The disk image mounts as a block device and is available to the Mac almost immediately. If a bootable system is found on disk, a smiling Mac icon will appear. MacPlus will then begin booting into the desktop.

## Models

The "Model" entry in the on-screen display selects Plus, SE, SE FDHD, 128K, 512K or 512Ke. The selection takes effect on "Apply and reset".

| Model | ROM file | ROM | RAM | Floppy drive | SCSI |
| --- | --- | --- | --- | --- | --- |
| Plus | boot0.rom | 128K | 1MB or 4MB | 800K double-sided | yes |
| SE | boot1.rom | 256K | 1MB or 4MB | 800K double-sided | yes |
| SE FDHD | boot3.rom | 256K | 1MB or 4MB | 1.44 MB SuperDrive | yes |
| 512Ke | boot0.rom | 128K | 512K | 800K double-sided | no |
| 512K | boot2.rom | 64K | 512K | 400K single-sided | no |
| 128K | boot2.rom | 64K | 128K | 400K single-sided | no |

The "Memory" option applies to the Plus and SE only; the SCSI, CD-ROM and CD Volume entries are greyed out on models without a SCSI bus. The 128K and 512K have a single-sided drive and a ROM that predates HFS, so their disks must be 400K MFS images.

### Alternate and hacked ROMs

"Load ROM" reads a .rom or .bin file and resets the Mac. The ROM stays in place until the model is changed or the core is reloaded. The reset applies pending options too, so the ROM belongs to the model the menu shows.

The Plus, 512Ke, 512K and 128K take 64K or 128K ROMs. The SE and SE FDHD take 256K ROMs. These sizes also apply to the bootN.rom files, so a 128K Plus ROM saved as `boot2.rom` turns the 128K and 512K models into enhanced machines. Loading an unsupported size through the menu returns to the model's boot ROM.

On the Plus, 512Ke, 512K and 128K, **Load ROM** also accepts a complete 1 MiB (1,048,576 byte) [Macintosh ROM-inator](https://www.bigmessowires.com/rom-adapter/rom-inator-instructions.pdf) image. The core maps it read-only at `$400000–$4FFFFF`. For the original ROM-inator firmware, hold **R** at the startup prompt to boot from the ROM disk. The guest still needs enough RAM for the system on the disk.

Use a single combined file. For split EPROM dumps, interleave one byte from the high chip followed by one from the low chip, repeating through both files. The first 132 KiB contain the code and Happy Mac, the startup sound begins at file offset `0x21000`, and the ROM disk begins at `0x28000`. Individual code, sound and disk files cannot be loaded separately through **Load ROM**. Flash programming from inside the Mac is unsupported.

A ROM swap changes only the ROM. Loading the Plus ROM on the 128K model gives a Mac 128Ke: HFS and HD20 startup, but still 128K of RAM, a 400K single-sided drive and no SCSI. Loading it on the 512K model gives a 512K with a ROM-only upgrade, unlike the 512Ke model, which also has the 800K drive from Apple's upgrade kit.

## Floppy disk support

Floppy 1 in the OSD is the internal drive. Floppy 2 is the external drive by default.

For SE FDHD, supply a 256 KiB SE FDHD ROM as `boot3.rom` in the MacPlus folder and use System 6.0.3 or newer. Floppy 1 is the lower internal SuperDrive. Set **Advanced > FDHD Floppy 2** and choose **Apply and reset** to use the desired configuration. The core uses the SE/30 SWIM and cell-buffered drive implementation for GCR and MFM reads and writes, and supports Apple HD20. Quartus resource use, timing, and MiSTer media operation for this port await hardware validation.

| Setting | Floppy 2 |
| --- | --- |
| External (default) | External SuperDrive, with the upper bay empty |
| Internal | Upper internal SuperDrive |
| Internal (800K) | Upper internal 800K GCR drive, as in the Apple upgrade configuration |

The upper-bay options leave the external connector available for an HD20. SE FDHD uses the SE/30 SWIM and cell-buffered drive implementation.

The floppy slots accept 400 KB and 800 KB GCR images. Use raw sector images, read-only Disk Copy 4.2, or MOOF bitstreams up to 4 MiB. SE FDHD SuperDrive slots also accept 720 KB and 1.44 MB raw or Disk Copy 4.2 images, and 1.44 MB MFM MOOFs.

Raw sector images and MOOF bitstreams are writable by default on IWM and SE FDHD models. Disk Copy 4.2 images remain read-only. Setting "Floppy Write Protect" to On write-protects disks inserted afterwards, like sliding a disk's write-protect tab; a disk that is already mounted keeps the state it was inserted with. An image marked read-only on the SD card, or a MOOF whose own write-protect flag is set, stays write-protected either way. Disks can be erased and reformatted from the Mac (Special > Erase Disk), One-Sided or Two-Sided; an 800k image erased One-Sided becomes a 400k volume.

Floppy disk images cannot be loaded while the Mac accesses a floppy disk. Thus, it's recommended to wait for the desktop to appear until a second floppy can be inserted. Before loading a different disk image, it's recommended to eject the previously inserted disk image from within the OS.

Official system disk images are available from an archived Apple support page [here](https://web.archive.org/web/20141025043714/http://www.info.apple.com/support/oldersoftwarelist.html). Under Linux these can be converted into the desired dsk format using [Linux StuffIt](http://web.archive.org/web/20060205025441/http://www.stuffit.com/downloads/files/stuffit520.611linux-i386.tar.gz), unar, and [dc2dsk](http://www.bigmessowires.com/dc2dsk.c), in that order. A shell script has been provided for convenience at [releases/bin2dsk.sh](releases/bin2dsk.sh). 

## Hard disk support

The MacPlus core supports SCSI hard drive images up to 2GB (HFS) in size, with a .vhd or .img extension. The core currently implements only a subset of the SCSI commands. This is sufficient to read and write the disk, to boot from it, and to format it using the setup tools that come with System 6.0.8.

Two SCSI hard disks are supported, at SCSI IDs 6 and 5. The images to be used are selected from the "HDD (SCSI ID 6)" and "HDD (SCSI ID 5)" entries in the on-screen display (.img or .vhd). Copy the boot.vhd to MacPlus folder and it will be automatically mounted at start. The format of the disk image is the same as the one used by the SCSI2SD project, documented [here](http://www.codesrc.com/mediawiki/index.php?title=HFSFromScratch).

It has been tested that System 6.0.8 can format the SCSI disk, as well as doing a full installation from floppy disk to the harddisk. However, keep in mind the core is an early work in progress and expect data loss when working with HDD images.

A matching harddisk image file can be found [here](https://github.com/MiSTer-devel/MacPlus_MiSTer/tree/master/releases). This is a 20MB harddisk image with correct partitioning information and a basic SCSI driver installed. The data partition itself is empty and unformatted. After booting the Mac will thus ask whether the disk is to be initialized. Saying yes and giving the disk a name will result in a usable file system. You don't need to use the Setup tool to format this disk as it is already formatted, but you can format it if you want to. This has only been tested with System 6.0.8.

A tool to create harddisk images (with working SCSI driver and partition table) is available [here](https://diskjockey.onegeekarmy.eu/).

## Apple HD20 support

An Apple HD20, the hard disk that connects to the external floppy port, is selected from the "HD20" entry and takes the same .img or .vhd images as the SCSI disks. A floppy drive can be daisy-chained behind it, so the internal floppy, the HD20 and the external floppy are all usable at once. Capacity is not limited to the original's 20MB.

A Plus or 512Ke boots from the HD20 directly. The SE and SE FDHD ROMs also include HD20 startup support. A 512K needs Apple's "Hard Disk 20" startup floppy, and a 128K cannot use the drive. With the Plus ROM loaded (see [Alternate and hacked ROMs](#alternate-and-hacked-roms)), the 128K and 512K boot from the HD20 directly. With an HD20 mounted, a System without the HD20 driver cannot reach the external floppy, as on real hardware.

On SE FDHD, **External FDHD** places Floppy 2 behind a mounted HD20. With either upper-bay setting, Floppy 2 stays internal and the HD20 has the external port to itself.

## CD-ROM support

A SCSI CD-ROM drive at ID 3 is selected from the "CD-ROM (SCSI ID 3)" entry. ISO, TOAST, CUE/BIN and CHD images are accepted. The Mac cannot boot from CD; System 6 and 7 need Apple's CD-ROM driver installed on a hard disk before a disc will mount. Setting "CD-ROM Drive" under Advanced to Disabled removes the drive from the SCSI bus.

Audio tracks play through the core's audio output, mixed with the Mac's own sound, from CUE/BIN or CHD images. "CD Volume" sets the drive's own output level.

CD-ROM support needs a Main_MiSTer that knows about the MacPlus CD-ROM slot; the change is merged and reaches users with the next MiSTer binary release.

## CPU

The CPU speed can be adjusted to 8 MHz (original speed) or 16 MHz. This port implements a workaround to allow booting from SCSI when using the 16 MHz configuration.

The CPU model can be set to 68000 (the cycle-accurate fx68k), 68010 or 68020 (TG68K, which is not cycle-accurate). Changing the model takes effect on "Apply and reset".

At 8 MHz with the 68000, the core runs at the speed of a real machine: the CPU clock is 7.8336 MHz and bus accesses take the wait states of a real Plus or SE, including video's share of RAM. 16 MHz and the 68010/68020 keep the previous, faster timing.

## Video

The core outputs the Mac's own 512x342 picture at the real 22.25 kHz / 60.15 Hz, and the MiSTer scaler sizes it for the display. Scale set to V-Integer gives a sharp 3x picture on a 1080p display. A VGA monitor that cannot sync to 22 kHz needs `vga_scaler=1` in the `[MacPlus]` section of MiSTer.ini.

Open `MacPlus_TV525.qpf` for the experimental 480i build. It uses the same core as `MacPlus.qpf`, with a 525-line interlaced output backed by MiSTer DDRAM. The Video page's Deflicker option offers Strong, Adaptive, Off and Mild. Adaptive works like Strong but filters more lightly at sharp edges. Quartus writes the TV525 build to `output_files_tv525`. Hardware qualification is pending.

## Memory

1MB and 4MB memory configurations are available on the Plus and the SE; the other models had their RAM soldered down and always report their own size. Cold boot with 4MB RAM selected takes some time before it starts to boot from FDD/SCSI, so be patient. Warm boot won't take as long.

## Keyboard

The Alt key is mapped to the Mac's Command (⌘) key, and the Windows key is mapped to the Mac's Option (⌥) key. Core emulates keyboard with numeric keypad.

## Mouse

"Mouse Speed" sets how many host mouse counts make one Mac mouse count; higher is slower. The default of 8 suits a typical mouse of about 1400 cpi. It applies to the Plus mouse and the SE's ADB mouse alike.

## PRAM

The Mac keeps settings such as the sound volume, the mouse and keyboard settings and the alarm clock in parameter RAM (PRAM). The core models the Plus clock chip with its 256 bytes on every model; the 128K and 512K ROMs use only the first 20 bytes, as on the originals. To keep PRAM across core loads, mount an image with "Load PRAM image" under Advanced; a default one is included as `releases/MacPlus.nvr`. The core then:

- loads it when the core starts (if the Mac is already running by then, it restarts once to use it);
- saves it a couple of seconds after the Mac last changes PRAM, and whenever the OSD opens;
- when you mount a different image while the Mac is running, shows "Changes pending" and switches to the new image at the next reset. The running Mac's settings are not saved into the new file.

"Clear PRAM and reset" under Advanced clears PRAM, and the mounted image with it, then restarts the Mac, which writes its default settings. The Plus ROM has no keyboard shortcut for this, and the original's equivalent was removing the battery.

The SE FDHD cell path uses `se30_swim.v`, `se30_fdhd.v`, `se30_flp_encoder.v`, and `se30_flp_decoder.v` from the SE/30 family at `758421c`. `fdhd_cell_drive.sv` adapts its word requests to the Plus SDRAM byte slots and connects writeback to the existing image writer. Run `sh sim/floppy/run.sh` from the repository root using Icarus Verilog for the cell-drive integration, SE bus, MOOF metadata, HD sector writeback, and Plus IWM bounds regressions. Full-disk formatting, Quartus timing, and MiSTer operation still require validation.

"""Build only a RAM caller and the selected sector fixture. ROM stays intact."""
from pathlib import Path
import sys

image, out = map(Path, sys.argv[1:])
disk = image.read_bytes()
if disk[64:72].hex() != "000d4c0000004fc8":
    raise SystemExit("expected tagged Twiggy DC42")
data, tags = 84 + 851 * 512, 84 + 871424 + 851 * 12
sector = disk[tags:tags+12] + disk[data:data+512]
if sector[12:14] != b"LK":
    raise SystemExit("expected boot signature at physical block 851")
(out / "sector.hex").write_text(sector.hex("\n", 1) + "\n")

# Initialize IWM mode $1F, select internal drive, motor on, Q6/Q7 low.
# A5 is VIA port A (bit 7 high), A6 is the SCC, A0 is the read buffer.
# Call the actual address and data routines and expose D0-D2 for assertions.
stub = """
207c 00df e1ff
4a28 1000 4a28 1a00 4a28 1c00 117c 001f 1e00
4a28 1c00 4a28 1800 4a28 1400 4a28 1200
2a7c 00ef fffe 2c7c 009f fffe 207c 0000 2000
4eb9 0040 1d3a
31c0 0800 31c1 0802 31c2 0804
4eb9 0040 1df8
31c0 0810 60fe
"""
(out / "stub.hex").write_text("0001 0000 0000 1000\n@800\n" + stub)

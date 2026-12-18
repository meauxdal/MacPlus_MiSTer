"""Reassemble the four user-supplied ROM dumps without modifying them."""
import hashlib
from pathlib import Path
import sys

source, out = map(Path, sys.argv[1:])
rom = bytearray(65536)
for lane, label in enumerate(("HIGH", "LOW")):
    for bank in range(2):
        chip = (source / f"{label}{bank}B.BIN").read_bytes()
        if len(chip) != 16384:
            raise SystemExit("Expected four 16 KiB ROM chips")
        start = bank * 32768 + lane
        rom[start:start + 32768:2] = chip

if hashlib.md5(rom).hexdigest() != "4f28b54a2c6d699b596a1e6072a57f58":
    raise SystemExit("Unexpected Twiggy ROM revision or chip order")
out.write_text(rom.hex("\n", 2) + "\n")
print("Verified Twiggy.ROM, reset PC", rom[4:8].hex())

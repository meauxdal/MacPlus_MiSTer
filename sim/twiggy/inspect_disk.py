"""Inspect preserved Macintosh Twiggy disks without modifying side order."""
import struct
import sys
from pathlib import Path


def checksum(data):
    total = 0
    for (word,) in struct.iter_unpack(">H", data):
        total = (total + word) & 0xffffffff
        total = (total >> 1) | ((total & 1) << 31)
    return total


def inspect(path):
    image = path.read_bytes()
    if len(image) not in (891932, 892928):
        raise ValueError(f"{path}: unexpected image length")
    size, tags, data_sum, tag_sum, fmt, magic = struct.unpack_from(">IIIIHH", image, 64)
    if (size, tags, fmt, magic) != (1702 * 512, 1702 * 12, 0x5401, 0x0100):
        raise ValueError(f"{path}: unexpected Twiggy header")
    data = image[84:84 + size]
    # Disk Copy excludes the first tag from the checksum.
    if checksum(data) != data_sum or checksum(image[84 + size + 12:84 + size + tags]) != tag_sum:
        raise ValueError(f"{path}: bad data or tag checksum")
    print(f"{path.name}: data and tags OK, padding {len(image) - 84 - size - tags}")
    for base in (0, 851):
        offset = base * 512
        print(f"  block {base}: {data[offset:offset+4].hex()}, "
              f"block {base + 2}: {data[offset+1024:offset+1026].hex()}")


if __name__ == "__main__":
    if not sys.argv[1:]:
        raise SystemExit("usage: python3 inspect_disk.py IMAGE.dc42 ...")
    for name in sys.argv[1:]:
        inspect(Path(name))

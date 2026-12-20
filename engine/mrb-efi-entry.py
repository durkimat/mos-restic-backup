#!/usr/bin/env python3
"""mrb-efi-entry.py <partuuid> [efivars-dir] - print the number (4 hex digits) of the UEFI boot entry that
starts from the partition with this PARTUUID, or nothing when none does.

Boot entries carry a "hard drive" node holding the partition signature: a GPT partition GUID, or for an
MBR disk the 4 byte disk signature plus the partition number (blkid shows those as "8120c3e9-01").
Exit 0 and a number: found. Exit 1: no entry matches. Exit 2: the entries cannot be read.
"""
import glob
import os
import re
import struct
import sys
import uuid


def hard_drive_nodes(data):
    """Yield (partition number, signature bytes, signature type) for every hard drive node of one entry."""
    # EFI_LOAD_OPTION: attributes(4) file-path-list-length(2) description(UTF-16, NUL ended) device path
    plen = struct.unpack("<H", data[4:6])[0]
    i = 6
    while data[i:i + 2] != b"\0\0":
        i += 2
    path = data[i + 2:i + 2 + plen]
    while len(path) >= 4:
        kind, sub, length = path[0], path[1], struct.unpack("<H", path[2:4])[0]
        if length < 4:
            break
        if kind == 4 and sub == 1 and length >= 42:   # media, hard drive
            num, _start, _size = struct.unpack("<IQQ", path[4:24])
            yield num, path[24:40], path[41]
        if kind == 0x7F:
            break
        path = path[length:]


def main():
    if len(sys.argv) < 2:
        return 2
    want = sys.argv[1].lower()
    base = sys.argv[2] if len(sys.argv) > 2 else "/sys/firmware/efi/efivars"
    files = sorted(glob.glob(os.path.join(base, "Boot[0-9A-F][0-9A-F][0-9A-F][0-9A-F]-*")))
    if not files:
        return 2
    mbr = re.fullmatch(r"([0-9a-f]{8})-([0-9a-f]{2})", want)
    for f in files:
        number = os.path.basename(f)[4:8]
        try:
            with open(f, "rb") as fh:
                data = fh.read()[4:]        # the first 4 bytes are the variable's attributes
            for num, sig, kind in hard_drive_nodes(data):
                if kind == 2 and str(uuid.UUID(bytes_le=sig)) == want:
                    print(number)
                    return 0
                if kind == 1 and mbr and struct.unpack("<I", sig[:4])[0] == int(mbr.group(1), 16) and num == int(mbr.group(2), 16):
                    print(number)
                    return 0
        except (OSError, struct.error, IndexError):
            continue
    return 1


sys.exit(main())

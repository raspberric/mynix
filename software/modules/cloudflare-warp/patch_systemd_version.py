"""Patch the missing-vendor-suffix path in WARP 2026.3.846.0, x86_64 Linux.

The eight-byte replacement sends an unsuffixed version through WARP's existing
version parser and minimum-version check. It does not force a supported result.
The complete detector function is fingerprinted before modifying the binary.
"""

import argparse
import hashlib
from pathlib import Path
import struct


DETECTOR_SYMBOL = "28version_supports_dbus_config"
DETECTOR_SIZE = 1549
DETECTOR_SHA256 = "bb560012ae40c78962de8bae20111c5bf34b969a491980893d74711dbf087dc3"
PATCH_OFFSET = 0x12A
PARSER_OFFSET = 0x198
ORIGINAL = bytes.fromhex("488dbc24b0000000")
# mov rax,r14 (full string length); jmp to the existing version parser.
REPLACEMENT = bytes.fromhex("4c89f0e966000000")


class Elf64:
    def __init__(self, data):
        self.data = data
        if len(data) < 64 or data[:6] != b"\x7fELF\x02\x01":
            raise ValueError("Expected a little-endian ELF64 executable")
        if struct.unpack_from("<H", data, 18)[0] != 62:
            raise ValueError("The WARP parser patch supports only x86_64")
        self.phoff = struct.unpack_from("<Q", data, 32)[0]
        self.shoff = struct.unpack_from("<Q", data, 40)[0]
        self.phsize, self.phnum, self.shsize, self.shnum = struct.unpack_from("<HHHH", data, 54)

    def file_offset(self, address, length):
        for i in range(self.phnum):
            header = self.phoff + i * self.phsize
            kind = struct.unpack_from("<I", self.data, header)[0]
            offset, virtual = struct.unpack_from("<QQ", self.data, header + 8)
            size = struct.unpack_from("<Q", self.data, header + 32)[0]
            if kind == 1 and virtual <= address and address + length <= virtual + size:
                return offset + address - virtual
        raise ValueError("Requested instructions are not in a file-backed ELF load segment")

    def symbol(self, fragment):
        matches = []
        for i in range(self.shnum):
            section = self.shoff + i * self.shsize
            if struct.unpack_from("<I", self.data, section + 4)[0] != 2:
                continue
            offset, size = struct.unpack_from("<QQ", self.data, section + 24)
            link = struct.unpack_from("<I", self.data, section + 40)[0]
            stride = struct.unpack_from("<Q", self.data, section + 56)[0]
            strings_section = self.shoff + link * self.shsize
            strings = struct.unpack_from("<Q", self.data, strings_section + 24)[0]
            if stride != 24:
                raise ValueError("Unexpected ELF symbol-table layout")
            for entry in range(offset, offset + size, stride):
                name, info, _, _, address, length = struct.unpack_from("<IBBHQQ", self.data, entry)
                if info & 15 != 2:
                    continue
                start = strings + name
                end = self.data.find(b"\0", start)
                if fragment.encode() in self.data[start:end]:
                    matches.append((address, length))
        if len(matches) != 1:
            raise ValueError(f"Expected one function matching {fragment!r}; found {len(matches)}")
        return matches[0]


def verify_binary(data, *, patched=False):
    elf = Elf64(data)
    address, size = elf.symbol(DETECTOR_SYMBOL)
    if size != DETECTOR_SIZE:
        raise ValueError("Unsupported WARP detector size; review the patch for this release")
    offset = elf.file_offset(address, size)
    code = bytearray(data[offset:offset + size])
    expected = REPLACEMENT if patched else ORIGINAL
    if code[PATCH_OFFSET:PATCH_OFFSET + len(expected)] != expected:
        raise ValueError("Unexpected instructions at the WARP patch site; refusing to modify it")
    code[PATCH_OFFSET:PATCH_OFFSET + len(ORIGINAL)] = ORIGINAL
    if hashlib.sha256(code).hexdigest() != DETECTOR_SHA256:
        raise ValueError("WARP detector fingerprint differs; review the patch for this release")
    # Verify that the jump still targets the numeric parser inside this function.
    displacement = struct.unpack_from("<i", REPLACEMENT, 4)[0]
    if PATCH_OFFSET + len(REPLACEMENT) + displacement != PARSER_OFFSET:
        raise ValueError("Invalid replacement jump target")
    return elf, address, offset


def patch_bytes(data):
    _, _, offset = verify_binary(data)
    result = bytearray(data)
    start = offset + PATCH_OFFSET
    result[start:start + len(ORIGINAL)] = REPLACEMENT
    verify_binary(result, patched=True)
    return bytes(result)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    args = parser.parse_args()
    try:
        data = args.binary.read_bytes()
        patched = patch_bytes(data)
    except (OSError, ValueError, struct.error) as error:
        parser.exit(1, f"WARP parser patch refused: {error}\n")
    args.binary.write_bytes(patched)
    print("Patched WARP's missing-suffix branch; original version validation retained")


if __name__ == "__main__":
    main()

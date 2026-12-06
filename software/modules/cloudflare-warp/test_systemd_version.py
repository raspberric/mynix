"""Run the real WARP detector with mocked D-Bus Version inputs, without a daemon.

Only connection/proxy setup and the Version getter are replaced in a private
in-memory ELF copy. The detector, including the patched branch and its numeric
parser, runs unchanged. No host DNS, service state, or on-disk binary is modified.
"""

import argparse
import ctypes
import hashlib
import os
from pathlib import Path
import struct

from patch_systemd_version import Elf64, patch_bytes, verify_binary


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--unpatched", action="store_true")
    mode.add_argument("--patch-in-memory", action="store_true")
    args = parser.parse_args()
    original = args.binary.read_bytes()
    original_hash = hashlib.sha256(original).hexdigest()
    data = bytearray(patch_bytes(original) if args.patch_in_memory else original)
    elf, detector, _ = verify_binary(data, patched=not args.unpatched)

    # Permit dlopen of this private PIE copy; do not execute the daemon entrypoint.
    for i in range(elf.phnum):
        header = elf.phoff + i * elf.phsize
        if struct.unpack_from("<I", data, header)[0] != 2:
            continue
        offset = struct.unpack_from("<Q", data, header + 8)[0]
        size = struct.unpack_from("<Q", data, header + 32)[0]
        for entry in range(offset, offset + size, 16):
            tag, value = struct.unpack_from("<QQ", data, entry)
            if tag == 0x6FFFFFFB:
                struct.pack_into("<Q", data, entry + 8, value & ~0x08000000)

    fd = os.memfd_create("warp-parser-test", 0)
    with os.fdopen(os.dup(fd), "wb") as output:
        output.write(data)
    library = ctypes.CDLL(f"/proc/self/fd/{fd}")
    libdl = ctypes.CDLL("libdl.so.2")
    libdl.dlinfo.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
    link_map = ctypes.c_void_p()
    assert libdl.dlinfo(library._handle, 2, ctypes.byref(link_map)) == 0
    base = ctypes.c_void_p.from_address(link_map.value).value
    libc = ctypes.CDLL(None)
    libc.malloc.argtypes = [ctypes.c_size_t]
    libc.malloc.restype = ctypes.c_void_p
    libc.mprotect.argtypes = [ctypes.c_void_p, ctypes.c_size_t, ctypes.c_int]
    version = b""

    @ctypes.CFUNCTYPE(ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p)
    def version_getter(result, _proxy):
        pointer = libc.malloc(max(1, len(version)))
        ctypes.memmove(pointer, version, len(version))
        values = (ctypes.c_uint64 * 4).from_address(result)
        values[:] = [21, len(version), pointer, len(version)]
        return result

    def replace(address, instructions):
        page = address & ~4095
        length = ((address + len(instructions) - page + 4095) // 4096) * 4096
        assert libc.mprotect(page, length, 7) == 0
        ctypes.memmove(address, instructions, len(instructions))

    getter, _ = elf.symbol("systemd_manager20ManagerProxyBlocking7version")
    callback = ctypes.cast(version_getter, ctypes.c_void_p).value
    replace(base + getter, b"\x48\xb8" + struct.pack("<Q", callback) + b"\xff\xe0")

    # Skip only the connection/proxy constructor. The fingerprint guards these
    # version-specific ABI details, including the no-op proxy destructor below.
    arc = ctypes.c_uint64(2)
    entry = base + detector + 0x14
    resume = base + detector + 0x5B
    skip_bus = b"\x48\xb8" + struct.pack("<Q", ctypes.addressof(arc)) + b"\x48\x89\x44\x24\x30"
    skip_bus += b"\xe9" + struct.pack("<i", resume - (entry + len(skip_bus) + 5))
    replace(entry, skip_bus)
    replace(base + detector + 0x1060, b"\xc3")
    detect = ctypes.CFUNCTYPE(ctypes.c_void_p, ctypes.c_void_p)(base + detector)

    def run(value):
        nonlocal version
        version = value.encode()
        arc.value = 2
        result = (ctypes.c_uint64 * 4)()
        detect(ctypes.byref(result))
        return result[0]

    results = {0: "native D-Bus", 1: "legacy configuration", 2: "parse error", 3: "D-Bus error"}
    cases = [
        ("260.2", 2 if args.unpatched else 0),
        ("260.2-nixos", 0),
        ("252.2", 2 if args.unpatched else 1),
        ("252.2-ubuntu", 1),
        ("252.3", 2 if args.unpatched else 0),
        ("252.3-ubuntu", 0),
        ("251-1", 1),
        ("", 2),
        ("-nixos", 2),
    ]
    for value, expected in cases:
        actual = run(value)
        print(f"{value!r}: {results.get(actual, actual)}", flush=True)
        assert actual == expected, (value, actual, expected)

    if not args.unpatched:
        # Unsuffixed malformed input must follow the same validation as the
        # existing suffixed path; do not invent or bypass version semantics.
        for value in ["invalid", ".", "260..2"]:
            assert run(value) == run(value + "-test"), value

    # A different detector or an already-patched input must not be patched blindly.
    if args.unpatched or args.patch_in_memory:
        patched = patch_bytes(original)
        assert len(patched) == len(original)
        assert sum(a != b for a, b in zip(original, patched)) <= 8
        try:
            patch_bytes(patched)
        except ValueError:
            pass
        else:
            raise AssertionError("Patcher accepted an already-patched binary")
        _, _, detector_offset = verify_binary(original)
        changed = bytearray(original)
        changed[detector_offset] ^= 1
        try:
            patch_bytes(changed)
        except ValueError:
            pass
        else:
            raise AssertionError("Patcher accepted an altered detector fingerprint")

    assert hashlib.sha256(args.binary.read_bytes()).hexdigest() == original_hash
    os.close(fd)
    print("PASS: actual WARP parser, version threshold, malformed input, and binary guards")


if __name__ == "__main__":
    main()

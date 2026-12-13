"""Rebuild the small, deterministic archives used by the ZIP examples."""

import argparse
import pathlib
import struct
import zlib


def archive(entries):
    """Encode local records and a directory with fixed DOS date 1980-01-01."""
    data = bytearray()
    directory = bytearray()
    for name, method, decoded, payload in entries:
        flags = 0 if name.isascii() else 0x800
        filename = name.encode("utf-8")
        fields = struct.pack(
            "<5H3I2H", 20, flags, method, 0, 33, zlib.crc32(decoded),
            len(payload), len(decoded), len(filename), 0,
        )
        directory += struct.pack("<IH", 0x02014B50, 0x0314) + fields
        directory += struct.pack("<3H2I", 0, 0, 0, 0o100644 << 16, len(data))
        directory += filename
        data += struct.pack("<I", 0x04034B50) + fields + filename + payload
    end = struct.pack(
        "<I4H2IH", 0x06054B50, 0, 0, len(entries), len(entries),
        len(directory), len(data), 0,
    )
    return bytes(data + directory + end)


def fixtures():
    # Use a fixed raw DEFLATE stream so zlib versions cannot alter the fixture.
    compressed = bytes.fromhex("4b4c4a4ec48d00")
    assert zlib.decompress(compressed, -15) == b"abc" * 10
    entries = [
        ("note.txt", 0, b"Han", b"Han"),
        ("data/repeat.bin", 8, b"abc" * 10, compressed),
        ("空.txt", 0, b"", b""),
    ]
    yield "example.zip", archive(entries)
    yield "empty.zip", archive([])
    # Alter the first payload while retaining both copies of the original CRC.
    yield "bad-crc.zip", archive([("note.txt", 0, b"Han", b"han"), *entries[1:]])
    yield "unsafe-name.zip", archive([("../unsafe", 0, b"x", b"x")])
    yield "unsupported.zip", archive([("note.txt", 99, b"Han", b"Han")])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--write", action="store_true", help="replace the five fixtures")
    args = parser.parse_args()
    for name, payload in fixtures():
        path = pathlib.Path(__file__).with_name(name)
        if args.write:
            path.write_bytes(payload)
        if path.read_bytes() != payload:
            raise SystemExit(f"{name} differs from its reference bytes")
        print(f"{name}  {len(payload)} bytes")

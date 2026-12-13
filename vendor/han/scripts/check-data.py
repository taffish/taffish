#!/usr/bin/env python3
"""Generate reproducible, offline differential tests for Han's binary APIs."""

import argparse
import hashlib
from pathlib import Path
import random
import subprocess
import tempfile
import zipfile
import zlib


ROOT = Path(__file__).resolve().parents[1]


def reference(wire):
    decoder = zlib.decompressobj(-15)
    try:
        plain = decoder.decompress(wire, 1 << 20)
    except zlib.error:
        return None
    return plain if decoder.eof and not decoder.unused_data else None


def generate(folder, seed):
    rng = random.Random(seed)
    sizes = [0, 1, 2, 3, 7, 55, 56, 63, 64, 65, 255, 256, 257, 4095, 4096,
             32767, 32768, 32769, 65535, 65536, 65537]
    methods = [zlib.Z_DEFAULT_STRATEGY, zlib.Z_FIXED, zlib.Z_HUFFMAN_ONLY, zlib.Z_RLE]
    with ((folder / "cases.sexp").open("w", encoding="ascii") as index,
          (folder / "wires.bin").open("wb") as wires,
          (folder / "plain.bin").open("wb") as expected,
          zipfile.ZipFile(folder / "mixed.zip", "w") as archive):
        def add(wire, name=None):
            plain = reference(wire)
            wires.write(wire)
            if plain is None:
                print(f"({len(wire)} nil)", file=index)
                return
            expected.write(plain)
            sha = hashlib.sha256(plain).hexdigest()
            member = f'"{name}"' if name else 'nil'
            print(f'({len(wire)} {len(plain)} "{sha}" {zlib.crc32(plain)} {member})', file=index)

        for i in range(128):
            n = sizes[i] if i < len(sizes) else rng.randrange(16384)
            unit = rng.randbytes(rng.choice([1, 4, 128, 1023, max(1, n)]))
            data = (unit * (n // len(unit) + 1))[:n]
            compressor = zlib.compressobj(i % 10, zlib.DEFLATED, -15, 8, methods[i % 4])
            wire = compressor.compress(data[:n // 2])
            if i % 3 == 0:
                wire += compressor.flush(zlib.Z_SYNC_FLUSH)
            wire += compressor.compress(data[n // 2:]) + compressor.flush()
            if reference(wire) != data:
                raise RuntimeError("invalid reference stream")
            entry = zipfile.ZipInfo(f"batch/{i}.bin", (2000, 1, 1, 0, 0, 0))
            entry.compress_type = zipfile.ZIP_DEFLATED if i % 2 else zipfile.ZIP_STORED
            archive.writestr(entry, data)
            add(wire, entry.filename)
            add(wire[:-1])
            add(wire + b"\0")
            changed = bytearray(wire)
            changed[rng.randrange(len(changed))] ^= 1 << rng.randrange(8)
            add(bytes(changed))
        for _ in range(512):
            add(rng.randbytes(rng.randrange(48)))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seed", type=int, default=1951)
    parser.add_argument("--prepare", type=Path, help="create a new input directory for a Listener")
    parser.add_argument("--implementation", choices=("sbcl", "ccl", "ecl", "lispworks"), default="sbcl")
    parser.add_argument("--lisp", help="path to the Lisp executable")
    args = parser.parse_args()
    print(f"seed={args.seed}, zlib={zlib.ZLIB_RUNTIME_VERSION}", flush=True)
    if args.prepare:
        args.prepare.mkdir()
        generate(args.prepare, args.seed)
        return
    with tempfile.TemporaryDirectory(prefix="han-check-data-") as work:
        folder = Path(work).resolve()
        generate(folder, args.seed)
        opts = {"sbcl": ["--noinform", "--no-sysinit", "--no-userinit", "--script"],
                "ccl": ["--no-init", "--batch", "--quiet", "--load"],
                "ecl": ["-norc", "-nodebug", "-shell"],
                "lispworks": ["-build"]}
        # Use a private working directory for the generated inputs. The driver
        # itself locates the checkout relative to its own source file.
        command = [args.lisp or args.implementation, *opts[args.implementation],
                   str(ROOT / "scripts/check-data.lisp")]
        subprocess.run(command, cwd=folder, check=True)


if __name__ == "__main__":
    main()

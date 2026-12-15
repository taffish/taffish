"""Compare release transport files with an already authenticated macOS archive."""

import hashlib
from pathlib import Path
import stat
import sys


CHUNK = 8 * 1024 * 1024


def regular_size(path):
    info = path.lstat()
    if not stat.S_ISREG(info.st_mode):
        raise ValueError(f"expected a regular file: {path}")
    return info.st_size


def verify(archive):
    size = regular_size(archive)
    count = (size + CHUNK - 1) // CHUNK
    if not 1 <= count <= 64:
        raise ValueError(f"expected 1 to 64 parts for {archive}, got {count}")

    # Derive paths independently. Never open a filename supplied by the unsigned list.
    manifest = archive.with_name(archive.name + ".parts")
    names = [f"{archive.name}.part-{chr(97 + i // 26)}{chr(97 + i % 26)}" for i in range(count)]
    expected = {manifest.name, *names}
    actual = {p.name for p in archive.parent.iterdir()
              if p.name.endswith(".parts") or ".tar.xz.part-" in p.name or ".tar.gz.part-" in p.name}
    if actual != expected:
        raise ValueError(f"missing {sorted(expected - actual)}, unexpected {sorted(actual - expected)}")
    if regular_size(manifest) > 16384:
        raise ValueError(f"oversized manifest: {manifest}")

    rows = []
    with archive.open("rb") as source:
        for index, name in enumerate(names):
            part = archive.with_name(name)
            length = min(CHUNK, size - index * CHUNK)
            if regular_size(part) != length:
                raise ValueError(f"expected {length} bytes in {part}")
            data = part.read_bytes()
            if data != source.read(length):
                raise ValueError(f"{part} differs from the full archive")
            rows.append(f"{hashlib.sha256(data).hexdigest()}  {name}\n")
        if source.read(1):
            raise ValueError(f"unexpected trailing data in {archive}")
    if manifest.read_bytes() != "".join(rows).encode("ascii"):
        raise ValueError(f"incorrect part names, order or SHA256 in {manifest}")
    print(f"Verified {count} parts and {manifest.name} against {archive.name}")


if __name__ == "__main__":
    try:
        verify(Path(sys.argv[1]))
    except (OSError, ValueError) as error:
        sys.exit(f"release parts: {error}")

# SPDX-License-Identifier: CC0-1.0
"""Packs a file into short text parts that can be copied out of a terminal, and puts them together again.

    python3 backend/pack.py pack <file> [lines per part]
    python3 backend/pack.py unpack <file>

`pack` writes <file>.part-01, <file>.part-02 and so on: the file compressed and encoded as text,
every part with a header that carries its number and the SHA-256 of the whole file. `unpack` reads
the parts next to <file>, in any order, and writes <file> after checking the hash.
"""

import base64
import hashlib
import pathlib
import sys
import zlib

HEADER = "FHEIF-PART"


def pack(path, lines_per_part=60):
    data = path.read_bytes()
    digest = hashlib.sha256(data).hexdigest()
    text = base64.b64encode(zlib.compress(data, 9)).decode()
    lines = [text[i:i + 76] for i in range(0, len(text), 76)]
    parts = [lines[i:i + lines_per_part] for i in range(0, len(lines), lines_per_part)]
    names = []
    for index, part in enumerate(parts, start=1):
        name = path.with_name(f"{path.name}.part-{index:02d}")
        name.write_text(f"{HEADER} {index:02d}/{len(parts):02d} {digest}\n" + "\n".join(part) + "\n")
        names.append(name)
    return names


def unpack(path):
    found = {}
    total = digest = None
    for name in sorted(path.parent.glob(path.name + ".part-*")):
        lines = [line.strip() for line in name.read_text().splitlines() if line.strip()]
        tag, position, part_digest = lines[0].split()
        if tag != HEADER:
            raise SystemExit(f"{name} does not start with a part header")
        index, count = (int(value) for value in position.split("/"))
        if (total, digest) not in ((None, None), (count, part_digest)):
            raise SystemExit(f"{name} belongs to another file")
        total, digest = count, part_digest
        found[index] = "".join(lines[1:])
    if total is None or sorted(found) != list(range(1, total + 1)):
        raise SystemExit(f"parts found: {sorted(found)}; expected 1 to {total}")
    data = zlib.decompress(base64.b64decode("".join(found[index] for index in range(1, total + 1))))
    if hashlib.sha256(data).hexdigest() != digest:
        raise SystemExit("the parts do not give the file they were made from")
    path.write_bytes(data)
    return total


def main():
    if len(sys.argv) < 3 or sys.argv[1] not in ("pack", "unpack"):
        raise SystemExit(__doc__)
    path = pathlib.Path(sys.argv[2])
    if sys.argv[1] == "pack":
        for name in pack(path, int(sys.argv[3]) if len(sys.argv) > 3 else 60):
            print(name)
    else:
        print(f"{path} written from {unpack(path)} parts")


if __name__ == "__main__":
    main()

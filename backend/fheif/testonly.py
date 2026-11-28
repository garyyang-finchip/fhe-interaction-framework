# SPDX-License-Identifier: CC0-1.0
"""TEST ONLY. NOT CONFIDENTIAL.

A stand-in for the homomorphic backend with the same commands and the same files. Its "objects"
are plain bits. It exists to exercise the flow of requests and records quickly. It protects
nothing and proves nothing about confidentiality, and its profile says so on the ledger.
"""

import argparse
import json
import pathlib
import secrets
import sys

from . import programs

BANNER = "FHEIF-TEST-ONLY-NOT-CONFIDENTIAL"


class PlainGates:
    def __init__(self):
        self.multiplications = 0

    def xor(self, a, b):
        return a ^ b

    def negate(self, a):
        return a ^ 1

    def conj(self, a, b):
        self.multiplications += 1
        return a & b

    def pack(self, bits):
        return list(bits)


def write_object(path, values):
    pathlib.Path(path).write_text(json.dumps({"warning": BANNER, "values": values}))


def read_object(path):
    try:
        document = json.loads(pathlib.Path(path).read_text())
    except ValueError:
        document = {}
    if document.get("warning") != BANNER:
        raise ValueError("not an object of the test-only profile")
    return document["values"]


def public_dir(args):
    path = pathlib.Path(args.work) / "public" / f"epoch-{args.epoch}"
    path.mkdir(parents=True, exist_ok=True)
    return path


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("command")
    parser.add_argument("--work", required=True)
    parser.add_argument("--epoch", type=int, default=1)
    parser.add_argument("--holder")
    parser.add_argument("--index", type=int, default=0)
    parser.add_argument("--count", type=int, default=0)
    parser.add_argument("--depth", type=int, default=0)
    parser.add_argument("--value", type=int, default=0)
    parser.add_argument("--bits", type=int, default=16)
    parser.add_argument("--program")
    parser.add_argument("--inputs", nargs="*", default=[])
    parser.add_argument("--object")
    parser.add_argument("--partials", nargs="*", default=[])
    parser.add_argument("--length", type=int, default=1)
    parser.add_argument("--out")
    args = parser.parse_args(argv)
    public = public_dir(args)
    result = {"warning": BANNER}

    if args.command == "context":
        (public / "context.bin").write_text(BANNER)
    elif args.command == "keygen":
        directory = pathlib.Path(args.work) / "holders" / args.holder / f"epoch-{args.epoch}"
        directory.mkdir(parents=True, exist_ok=True)
        (directory / "secret.bin").write_text(secrets.token_hex(16))
        (public / f"pk-{args.index}.bin").write_text(f"{BANNER} epoch {args.epoch} holder {args.index}")
    elif args.command == "evalsum":
        (public / "joint-pk.bin").write_text(f"{BANNER} epoch {args.epoch} holders {args.count} {secrets.token_hex(8)}")
    elif args.command == "evalprod":
        pass
    elif args.command == "evalmult":
        (public / "evalmult.bin").write_text(f"{BANNER} epoch {args.epoch}")
    elif args.command == "encrypt":
        if not 0 <= args.value < (1 << args.bits):
            raise ValueError("value out of the declared range")
        write_object(args.out, {"epoch": args.epoch, "bits": [(args.value >> i) & 1 for i in range(args.bits)]})
    elif args.command == "execute":
        inputs = [read_object(path) for path in args.inputs]
        if any(item["epoch"] != args.epoch for item in inputs):
            raise ValueError("an input belongs to another key epoch")
        gates = PlainGates()
        outputs = programs.run(gates, args.program, [item["bits"] for item in inputs])
        flat = outputs[0] if len(outputs) == 1 and isinstance(outputs[0], list) else outputs
        write_object(args.out, {"epoch": args.epoch, "bits": flat})
        result["multiplications"] = gates.multiplications
    elif args.command == "partial":
        item = read_object(args.object)
        write_object(args.out, {"epoch": item["epoch"], "holder": args.holder, "bits": item["bits"], "shareEpoch": args.epoch})
    elif args.command == "fuse":
        parts = [read_object(path) for path in args.partials]
        complete = len({part["holder"] for part in parts}) == args.count and all(
            part["shareEpoch"] == part["epoch"] for part in parts
        )
        result["values"] = [parts[0]["bits"]] if complete else None
    else:
        raise SystemExit(f"unknown command {args.command}")
    json.dump(result, sys.stdout)


if __name__ == "__main__":
    main()

# SPDX-License-Identifier: CC0-1.0
"""One role, one process.

Every command runs in its own operating-system process and reads only the files named below.
A holder command reads that holder's own share. The execute, encrypt and fuse commands read no
share at all: `execute` has the context and the joint evaluation key and nothing else.

Layout under the work directory:

    public/epoch-N/      context.bin, pk-I.bin, evalshare-I.bin, evalsum.bin, evalprod-I.bin,
                         evalmult.bin, joint-pk.bin
    holders/NAME/epoch-N/secret.bin
"""

import argparse
import json
import pathlib
import sys
import time

from . import bfv


def public_dir(args):
    return pathlib.Path(args.work) / "public" / f"epoch-{args.epoch}"


def holder_dir(args):
    path = pathlib.Path(args.work) / "holders" / args.holder / f"epoch-{args.epoch}"
    path.mkdir(parents=True, exist_ok=True)
    return path


def context_of(args):
    return bfv.load_context((public_dir(args) / "context.bin").read_bytes())


def cmd_context(args):
    directory = public_dir(args)
    directory.mkdir(parents=True, exist_ok=True)
    context = bfv.make_context(args.depth)
    (directory / "context.bin").write_bytes(bfv.dump(context))
    return {"ringDimension": context.GetRingDimension(), "depth": args.depth}


def cmd_keygen(args):
    """A holder makes its share. The first holder starts the joint key; each next one extends it."""
    context, public = context_of(args), public_dir(args)
    if args.index == 0:
        pair = context.KeyGen()
        share = context.KeySwitchGen(pair.secretKey, pair.secretKey)
    else:
        previous = bfv.load_public_key((public / f"pk-{args.index - 1}.bin").read_bytes())
        pair = context.MultipartyKeyGen(previous)
        first = bfv.load_eval_key((public / "evalshare-0.bin").read_bytes())
        share = context.MultiKeySwitchGen(pair.secretKey, pair.secretKey, first)
    (holder_dir(args) / "secret.bin").write_bytes(bfv.dump(pair.secretKey))
    (public / f"pk-{args.index}.bin").write_bytes(bfv.dump(pair.publicKey))
    (public / f"evalshare-{args.index}.bin").write_bytes(bfv.dump(share))
    return {"holder": args.holder, "index": args.index}


def cmd_evalsum(args):
    """Public step: the sum of the holders' evaluation shares."""
    context, public = context_of(args), public_dir(args)
    total = bfv.load_eval_key((public / "evalshare-0.bin").read_bytes())
    for i in range(1, args.count):
        key = bfv.load_public_key((public / f"pk-{i}.bin").read_bytes())
        share = bfv.load_eval_key((public / f"evalshare-{i}.bin").read_bytes())
        total = context.MultiAddEvalKeys(total, share, key.GetKeyTag())
    (public / "evalsum.bin").write_bytes(bfv.dump(total))
    (public / "joint-pk.bin").write_bytes((public / f"pk-{args.count - 1}.bin").read_bytes())
    return {"count": args.count}


def cmd_evalprod(args):
    """A holder multiplies the summed evaluation shares by its own share."""
    context, public = context_of(args), public_dir(args)
    joint = bfv.load_public_key((public / "joint-pk.bin").read_bytes())
    secret = bfv.load_private_key((holder_dir(args) / "secret.bin").read_bytes())
    total = bfv.load_eval_key((public / "evalsum.bin").read_bytes())
    product = context.MultiMultEvalKey(secret, total, joint.GetKeyTag())
    (public / f"evalprod-{args.index}.bin").write_bytes(bfv.dump(product))
    return {"holder": args.holder, "index": args.index}


def cmd_evalmult(args):
    """Public step: the joint evaluation key."""
    context, public = context_of(args), public_dir(args)
    joint = bfv.load_public_key((public / "joint-pk.bin").read_bytes())
    total = bfv.load_eval_key((public / "evalprod-0.bin").read_bytes())
    for i in range(1, args.count):
        product = bfv.load_eval_key((public / f"evalprod-{i}.bin").read_bytes())
        total = context.MultiAddEvalMultKeys(total, product, joint.GetKeyTag())
    (public / "evalmult.bin").write_bytes(bfv.dump(total))
    return {"count": args.count}


def cmd_encrypt(args):
    context, public = context_of(args), public_dir(args)
    joint = bfv.load_public_key((public / "joint-pk.bin").read_bytes())
    data = bfv.pack_object(bfv.encrypt_bits(context, joint, args.value, args.bits))
    pathlib.Path(args.out).write_bytes(data)
    return {"bytes": len(data)}


def cmd_execute(args):
    """The executor: context, joint evaluation key, input objects. No share is read."""
    context, public = context_of(args), public_dir(args)
    context.InsertEvalMultKey([bfv.load_eval_key((public / "evalmult.bin").read_bytes())])
    inputs = [bfv.unpack_object(pathlib.Path(path).read_bytes()) for path in args.inputs]
    started = time.time()
    outputs, multiplications = bfv.run_program(context, args.program, inputs)
    data = bfv.pack_object(outputs)
    pathlib.Path(args.out).write_bytes(data)
    return {"program": args.program, "multiplications": multiplications, "seconds": round(time.time() - started, 2), "bytes": len(data)}


def cmd_partial(args):
    """A holder contributes to the decryption of one object with its own share."""
    context = context_of(args)
    secret = bfv.load_private_key((holder_dir(args) / "secret.bin").read_bytes())
    ciphertexts = bfv.unpack_object(pathlib.Path(args.object).read_bytes())
    data = bfv.pack_object(bfv.partial_decrypt(context, secret, ciphertexts, args.index == 0))
    pathlib.Path(args.out).write_bytes(data)
    return {"holder": args.holder, "bytes": len(data)}


def cmd_fuse(args):
    """The recipient combines the contributions. Without all of them the result is not the plaintext."""
    context = context_of(args)
    partials = [bfv.unpack_object(pathlib.Path(path).read_bytes()) for path in args.partials]
    try:
        return {"values": bfv.fuse(context, partials, args.length)}
    except Exception as error:  # an inconsistent set of contributions
        return {"values": None, "error": str(error)[:200]}


COMMANDS = {
    "context": cmd_context,
    "keygen": cmd_keygen,
    "evalsum": cmd_evalsum,
    "evalprod": cmd_evalprod,
    "evalmult": cmd_evalmult,
    "encrypt": cmd_encrypt,
    "execute": cmd_execute,
    "partial": cmd_partial,
    "fuse": cmd_fuse,
}


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("command", choices=sorted(COMMANDS))
    parser.add_argument("--work", required=True)
    parser.add_argument("--epoch", type=int, default=1)
    parser.add_argument("--holder")
    parser.add_argument("--index", type=int, default=0)
    parser.add_argument("--count", type=int, default=0)
    parser.add_argument("--depth", type=int, default=bfv.DEPTH)
    parser.add_argument("--value", type=int, default=0)
    parser.add_argument("--bits", type=int, default=16)
    parser.add_argument("--program")
    parser.add_argument("--inputs", nargs="*", default=[])
    parser.add_argument("--object")
    parser.add_argument("--partials", nargs="*", default=[])
    parser.add_argument("--length", type=int, default=1)
    parser.add_argument("--out")
    args = parser.parse_args(argv)
    json.dump(COMMANDS[args.command](args), sys.stdout)


if __name__ == "__main__":
    main()

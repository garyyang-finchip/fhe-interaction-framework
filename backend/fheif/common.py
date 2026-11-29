# SPDX-License-Identifier: CC0-1.0
"""Hashing and documents shared by the backend, the loop and the conformance cases."""

import json
import pathlib

from eth_utils import keccak

ROOT = pathlib.Path(__file__).resolve().parents[2]
EXAMPLES = ROOT / "assets" / "erc-8525" / "examples" / "matching"


def canonical(document):
    """The canonical form of a document: RFC 8785 for documents of strings, integers, booleans,
    arrays and objects. Documents of this framework hold no fractional numbers."""
    return json.dumps(document, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode("utf-8")


def hash_document(document):
    return keccak(canonical(document))


def ident(name):
    """A well-known identifier: the keccak256 hash of its name."""
    return keccak(name.encode("ascii"))


def load_example(relative):
    return json.loads((EXAMPLES / relative).read_text())


def hex32(value):
    return "0x" + bytes(value).hex()


CLASS_QUOTE = ident("fheif.example.class.quote")
CLASS_CAP = ident("fheif.example.class.cap")
CLASS_STATE_ONE = ident("fheif.example.class.state.best-quote")
CLASS_STATE_TWO = ident("fheif.example.class.state.match")
CLASS_VIEW = ident("fheif.example.class.view-output")

PROGRAM_IDENTITY = ident("fheif.program.identity")
AUDIENCE_PUBLIC = "0xFFfFfFffFFfffFFfFFfFFFFFffFFFffffFfFFFfF"

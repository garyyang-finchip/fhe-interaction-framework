#!/usr/bin/env python3
# SPDX-License-Identifier: CC0-1.0
"""Writes the test vectors from an implementation that shares no code with the contracts.

    python3 tools/vectors.py            writes assets/erc-8525/vectors/
    python3 tools/vectors.py --check    fails if the files on disk differ

Identifiers, typed-data digests and interface identifiers are computed here from their definitions
in the specification. The test suite replays them against the contracts.
"""

import argparse
import json
import pathlib
import sys

from eth_abi import encode
from eth_account import Account
from eth_account.messages import encode_typed_data
from eth_utils import keccak, to_checksum_address

ROOT = pathlib.Path(__file__).resolve().parent.parent
ASSETS = ROOT / "assets" / "erc-8525"
OUT = ASSETS / "vectors"

NAMES = [
    "fheif.evaluation.homomorphic", "fheif.evaluation.mixed", "fheif.evaluation.test-only",
    "fheif.record.open", "fheif.record.committed",
    "fheif.capability.submit-input", "fheif.capability.request-operation", "fheif.capability.execute-operation",
    "fheif.capability.accept-result", "fheif.capability.request-disclosure", "fheif.capability.receive-view",
    "fheif.capability.approve-disclosure", "fheif.capability.anchor-record",
    "fheif.program.identity",
    "fheif.proposition.input-well-formed", "fheif.proposition.input-constraint", "fheif.proposition.operation-correct",
    "fheif.proposition.decryption-correct", "fheif.proposition.disclosure-authorized", "fheif.proposition.business-accepted",
    "fheif.mechanism.none", "fheif.mechanism.self-declared", "fheif.mechanism.re-execution", "fheif.mechanism.committee",
    "fheif.mechanism.zk-proof", "fheif.mechanism.tee-attestation", "fheif.mechanism.optimistic-challenge",
    "fheif.mechanism.designated-verifier", "fheif.mechanism.ledger-state",
    "fheif.reason.unsupported", "fheif.reason.incompatible", "fheif.reason.undeterminable", "fheif.reason.resource",
    "fheif.reason.expired", "fheif.reason.not-yet-valid", "fheif.reason.scope-paused", "fheif.reason.scope-closed",
    "fheif.reason.policy-superseded", "fheif.reason.epoch-not-usable", "fheif.reason.view-retired", "fheif.reason.not-authorized",
    "fheif.record-kind.disclosure", "fheif.record-kind.batch-root",
]
TYPE_STRINGS = {
    "EIP712Domain": "EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)",
    "OperationRequest": "OperationRequest(bytes32 scopeId,uint64 policyVersion,bytes32 keyContextId,uint32 inputEpoch,uint32 outputEpoch,bytes32 programHash,bytes32 viewId,bytes32 outputClass,bytes32[] inputs,address requester,address executor,uint256 nonce,uint64 validUntil)",
    "DisclosureRequest": "DisclosureRequest(bytes32 scopeId,bytes32 objectId,bytes32 viewId,bytes32 keyContextId,uint32 keyEpoch,uint64 policyVersion,address audience,bytes32 deliveryKeyHash,address requester,uint256 nonce,uint64 validAfter,uint64 validUntil)",
}
DOMAIN = {"name": "FHE Interaction Framework", "version": "1"}
AUDIENCE_PUBLIC = "0xFFfFfFffFFfffFFfFFfFFFFFffFFFffffFfFFFfF"


def h(value):
    return "0x" + bytes(value).hex()


def label(text):
    return keccak(text.encode())


def canonical(document):
    return json.dumps(document, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode("utf-8")


def typed_fields(type_string):
    inner = type_string[type_string.index("(") + 1 : -1]
    return [tuple(reversed(part.split(" "))) for part in inner.split(",")]


def typed_digest(primary, message, chain_id, verifying):
    signable = encode_typed_data(full_message={
        "types": {
            "EIP712Domain": [{"name": n, "type": t} for n, t in typed_fields(TYPE_STRINGS["EIP712Domain"])],
            primary: [{"name": n, "type": t} for n, t in typed_fields(TYPE_STRINGS[primary])],
        },
        "primaryType": primary,
        "domain": dict(DOMAIN, chainId=chain_id, verifyingContract=verifying),
        "message": message,
    })
    return signable, keccak(b"\x19" + signable.version + signable.header + signable.body)


def interface_id(name):
    """XOR of the selectors of the functions an interface declares, from its compiled description."""
    path = ROOT / "out" / f"{name}.sol" / f"{name}.json"
    if not path.exists():
        sys.exit("run `forge build` first: interface identifiers are computed from the compiled interfaces")
    value = 0

    def canonical_type(item):
        if item["type"].startswith("tuple"):
            return "(" + ",".join(canonical_type(c) for c in item["components"]) + ")" + item["type"][5:]
        return item["type"]

    for item in json.loads(path.read_text())["abi"]:
        if item["type"] == "function":
            signature = f"{item['name']}({','.join(canonical_type(i) for i in item['inputs'])})"
            value ^= int.from_bytes(keccak(signature.encode())[:4], "big")
    return "0x" + value.to_bytes(4, "big").hex()


def build():
    constants = {
        "identifiers": {name: h(label(name)) for name in NAMES},
        "audiencePublic": AUDIENCE_PUBLIC,
        "domain": DOMAIN,
        "typeStrings": TYPE_STRINGS,
        "typeHashes": {name: h(label(text)) for name, text in TYPE_STRINGS.items()},
        "interfaceIds": {name: interface_id(name) for name in ("IFHEIFRegistry", "IFHEIFLedger", "IFHEIFAuthorizer")},
        "erc1271Magic": "0x1626ba7e",
    }

    chain_id = 11155111
    registry = to_checksum_address("0x" + "11" * 20)
    ledger = to_checksum_address("0x" + "22" * 20)
    creator = to_checksum_address("0x" + "33" * 20)
    key_creator = to_checksum_address("0x" + "44" * 20)
    submitter = to_checksum_address("0x" + "55" * 20)
    executor = to_checksum_address("0x" + "66" * 20)
    signer = Account.from_key(label("fheif.vectors.signer"))

    descriptor = label("vector profile descriptor")
    evaluation_class = label("fheif.evaluation.homomorphic")
    profile_id = keccak(encode(["bytes32", "bytes32"], [descriptor, evaluation_class]))
    salt = label("vector salt")
    key_context_id = keccak(encode(["uint256", "address", "address", "bytes32", "string"], [chain_id, registry, key_creator, salt, "key-context"]))
    scope_id = keccak(encode(["uint256", "address", "address", "bytes32", "string"], [chain_id, registry, creator, salt, "scope"]))
    program = label("vector program")
    output = label("vector view output")
    class_state = label("vector class state")
    class_other = label("vector class other")
    class_view = label("vector class view")
    classes = [class_state, class_other]
    view_id = keccak(encode(["bytes32"] * 5, [scope_id, program, output, key_context_id, keccak(b"".join(classes))]))
    commitment = label("vector input ciphertext")
    object_types = ["address", "bytes32", "bytes32", "uint32", "bytes32", "bytes32", "uint8", "bytes32", "uint256"]
    input_id = keccak(encode(object_types, [ledger, scope_id, key_context_id, 1, class_state, commitment, 1,
                                            b"\x00" * 12 + bytes.fromhex(submitter[2:]), 0]))

    operation = {
        "scopeId": scope_id, "policyVersion": 1, "keyContextId": key_context_id, "inputEpoch": 1, "outputEpoch": 1,
        "programHash": program, "viewId": view_id, "outputClass": class_view, "inputs": [input_id],
        "requester": signer.address, "executor": executor, "nonce": 7, "validUntil": 1900000000,
    }
    operation_signable, operation_id = typed_digest("OperationRequest", operation, chain_id, ledger)
    output_commitment = label("vector output ciphertext")
    output_id = keccak(encode(object_types, [ledger, scope_id, key_context_id, 1, class_view, output_commitment, 2, operation_id, 0]))

    disclosure = {
        "scopeId": scope_id, "objectId": output_id, "viewId": view_id, "keyContextId": key_context_id, "keyEpoch": 1,
        "policyVersion": 1, "audience": signer.address, "deliveryKeyHash": label("vector delivery key"),
        "requester": signer.address, "nonce": 8, "validAfter": 1800000000, "validUntil": 1900000000,
    }
    disclosure_signable, disclosure_id = typed_digest("DisclosureRequest", disclosure, chain_id, ledger)

    record_hash = label("vector record")
    record_salt = label("vector record salt")
    leaves = [label(f"vector leaf {i}") for i in range(4)]

    def pair(a, b):
        return keccak(encode(["bytes32", "bytes32"], sorted([a, b])))

    left, right = pair(leaves[0], leaves[1]), pair(leaves[2], leaves[3])

    def dump(message):
        return {k: (h(v) if isinstance(v, bytes) else [h(i) for i in v] if isinstance(v, list) else v) for k, v in message.items()}

    identifiers = {
        "chainId": chain_id,
        "registry": registry,
        "ledger": ledger,
        "profile": {"descriptorHash": h(descriptor), "evaluationClass": h(evaluation_class), "profileId": h(profile_id)},
        "keyContext": {"creator": key_creator, "salt": h(salt), "keyContextId": h(key_context_id)},
        "scope": {"creator": creator, "salt": h(salt), "scopeId": h(scope_id)},
        "view": {"programHash": h(program), "outputHash": h(output), "inputClasses": [h(c) for c in classes], "viewId": h(view_id)},
        "inputObject": {"submitter": submitter, "classId": h(class_state), "keyEpoch": 1, "commitment": h(commitment), "objectId": h(input_id)},
        "operation": {
            "request": dump(operation),
            "domainSeparator": h(operation_signable.header),
            "structHash": h(operation_signable.body),
            "operationId": h(operation_id),
            "signer": signer.address,
            "signature": h(signer.sign_message(operation_signable).signature),
        },
        "outputObject": {"commitment": h(output_commitment), "index": 0, "objectId": h(output_id)},
        "disclosure": {
            "request": dump(disclosure),
            "structHash": h(disclosure_signable.body),
            "disclosureId": h(disclosure_id),
            "signer": signer.address,
            "signature": h(signer.sign_message(disclosure_signable).signature),
        },
        "record": {"recordHash": h(record_hash), "salt": h(record_salt),
                   "commitment": h(keccak(encode(["bytes32", "bytes32"], [record_hash, record_salt])))},
        "batch": {"leaves": [h(leaf) for leaf in leaves], "root": h(pair(left, right)), "leafIndex": 2,
                  "proof": [h(leaves[3]), h(left)]},
    }

    examples = ASSETS / "examples" / "matching"
    documents = {
        "rule": "keccak256 of the canonical form (RFC 8785) of the document",
        "hashes": {path.relative_to(examples).as_posix(): h(keccak(canonical(json.loads(path.read_text()))))
                   for path in sorted(examples.rglob("*.json"))},
    }
    return {"constants.json": constants, "identifiers.json": identifiers, "documents.json": documents}


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    files = build()
    stale = []
    for name, document in files.items():
        text = json.dumps(document, indent=2) + "\n"
        path = OUT / name
        if args.check:
            if not path.exists() or path.read_text() != text:
                stale.append(name)
        else:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text)
            print(f"wrote {path.relative_to(ROOT)}")
    if stale:
        sys.exit("vectors differ from what the definitions give: " + ", ".join(stale))
    if args.check:
        print(f"vectors are what the definitions give: {len(files)} files")


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
# SPDX-License-Identifier: CC0-1.0
"""The matching case, end to end, against a deployed ledger.

Two suppliers submit private quotes and a client submits a private cap. An executor that holds no
share of the key finds the lower quote, checks it against the cap and derives one view per
audience, in three rounds with no decryption in between. Each audience receives its own view and
nothing else. The run then exercises refusals, a release stopped by a revocation, a pause, a policy
update with requests in flight, and a change of key epoch.

    python3.12 backend/loop.py --rpc http://127.0.0.1:8545 --out deployments/anvil

Every role is an account of its own on the ledger and a process of its own off it. A step that
does not give the result the specification gives fails the run.
"""

import argparse
import json
import os
import pathlib
import sys
import time

from eth_abi import encode
from eth_utils import keccak

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

from fheif import common, delivery, programs  # noqa: E402
from fheif.chain import RETRY_SECONDS, Chain  # noqa: E402
from fheif.common import AUDIENCE_PUBLIC, hash_document, hex32, ident, load_example  # noqa: E402
from fheif.roles import Backend, RecordedBackend  # noqa: E402
from fheif.store import Store  # noqa: E402

# Gas of one run on a local node, by role: deployments and everything else, rounded up. A network
# that prices state creation at 1,530 gas per byte (EIP-8037) uses about six times the first and
# up to three times the second; the funding of a run on such a network is sized from these figures.
LOCAL_GAS = {
    "controller": (8_400_000, 7_600_000),
    "client": (0, 10_000_000),
    "supplier-a": (0, 3_400_000),
    "executor": (0, 3_100_000),
    "supplier-b": (0, 2_100_000),
    "relayer": (0, 1_700_000),
    "verifier": (0, 1_600_000),
    "auditor": (0, 900_000),
    "supplier-d": (0, 600_000),
    "key-admin": (0, 500_000),
}
PUBLIC_DEPLOYMENT, PUBLIC_OTHER = 6, 3
FUNDING_GAS = 250_000  # allowance for one transfer to a role account that does not exist yet
ROLES = ["controller", "key-admin", "supplier-a", "supplier-b", "client", "supplier-d", "executor", "verifier", "auditor", "relayer"]
ZERO = b"\x00" * 32
CAP = {name: ident("fheif.capability." + name) for name in (
    "submit-input", "request-operation", "execute-operation", "accept-result", "request-disclosure",
    "receive-view", "approve-disclosure", "anchor-record")}
PROP = {name: ident("fheif.proposition." + name) for name in (
    "input-well-formed", "operation-correct", "decryption-correct", "disclosure-authorized")}
MECH = {name: ident("fheif.mechanism." + name) for name in ("none", "self-declared", "re-execution", "ledger-state")}
REASON = {name: ident("fheif.reason." + name) for name in (
    "expired", "scope-paused", "policy-superseded", "epoch-not-usable", "not-authorized")}
KIND_DISCLOSURE_RECORD = ident("fheif.record-kind.disclosure")
RECORD_OPEN = ident("fheif.record.open")
OPERATION_STATUS = ["NONE", "ADMITTED", "RESULT_SUBMITTED", "ACCEPTED", "REJECTED", "FAILED", "CANCELLED", "EXPIRED"]
DISCLOSURE_STATUS = ["NONE", "REQUESTED", "AUTHORIZED", "RELEASED", "REFUSED", "EXPIRED"]
EPOCH_STATUS = ["NONE", "ACTIVE", "RETIRED", "REVOKED"]
OPERATION_FIELDS = ["scopeId", "policyVersion", "keyContextId", "inputEpoch", "outputEpoch", "programHash", "viewId",
                    "outputClass", "inputs", "requester", "executor", "nonce", "validUntil"]
DISCLOSURE_FIELDS = ["scopeId", "objectId", "viewId", "keyContextId", "keyEpoch", "policyVersion", "audience",
                     "deliveryKeyHash", "requester", "nonce", "validAfter", "validUntil"]


class Loop:
    def __init__(self, args):
        self.args = args
        self.bits = args.bits
        self.chain = Chain(args.rpc, args.rehearse)
        self.out = pathlib.Path(args.out)
        self.out.mkdir(parents=True, exist_ok=True)
        work = pathlib.Path(args.work).resolve()
        self.backend = RecordedBackend(work, args.artifacts) if args.backend == "recorded" else Backend(work, args.backend)
        if args.backend == "recorded":
            self.bits = self.backend.source["bits"]
        self.store = Store(work / "store")
        self.run_tag = args.run_tag or time.strftime("%Y%m%dT%H%M%SZ", time.gmtime())
        self.salt = keccak(("fheif.example.run." + self.run_tag).encode())
        self.checks = []
        self.failed = False
        self.counter = int(time.time()) * 1000
        self.objects = {}      # key -> {id, commitment, epoch}
        self.views = {}        # name -> view id
        self.programs = {}     # name -> program hash
        self.grants = {}       # label -> grant id
        self.delivery = {role: delivery.new_delivery_key() for role in ROLES}
        self.holders = {1: ["supplier-a", "supplier-b", "client"], 2: ["supplier-a", "client", "supplier-d"]}
        self.documents = {}
        self.window = 3600
        self.short = args.short_window or (45 if self.chain.local else 240)

    # Bookkeeping

    def say(self, text):
        print(text, flush=True)

    def check(self, name, passed, detail=""):
        self.checks.append({"check": name, "passed": bool(passed), "detail": detail})
        self.say(("PASS  " if passed else "FAIL  ") + name + (f"  [{detail}]" if detail else ""))
        if not passed:
            self.failed = True

    def refused(self, name, role, call, error, reason=None):
        """A call that the specification says is refused: checked without sending it. On a public
        network the call is made again a few times if the answer is another one, because an
        endpoint may answer from a node that has not yet seen the transaction before."""
        attempts = 1 if self.chain.local else 4
        for attempt in range(attempts):
            got, data = self.chain.refusal(role, call)
            passed = got == error
            detail = f"{got}"
            if passed and reason is not None:
                given = bytes.fromhex(data[2:])[36:68]
                passed = given == REASON[reason]
                detail += f"({reason})" if passed else "(another reason)"
            if passed or attempt == attempts - 1:
                break
            time.sleep(RETRY_SECONDS)
        self.check(name, passed, detail)

    def address(self, role):
        return self.chain.account(role).address

    def send(self, role, call, label):
        return self.chain.send(role, call, label)

    def next_nonce(self):
        self.counter += 1
        return self.counter

    def version(self):
        return self.chain.read(self.registry.functions.scopeOf(self.scope_id))[3]

    def document(self, name, document):
        self.documents[name] = document
        directory = self.out / "documents"
        directory.mkdir(parents=True, exist_ok=True)
        (directory / f"{name}.json").write_text(json.dumps(document, indent=2) + "\n")
        return hash_document(document)

    # Phase 0: deployment and declarations

    def deploy(self):
        chain = self.chain
        address = chain.deployer.address
        if not chain.local:
            _, ceiling = chain.fees()
            amounts = {role: (PUBLIC_DEPLOYMENT * deployment + PUBLIC_OTHER * other) * 13 // 10 * ceiling
                       for role, (deployment, other) in LOCAL_GAS.items()}
            budget = sum(amounts.values()) + len(amounts) * FUNDING_GAS * ceiling
            balance = chain.balance(address)
            self.say(f"deployer {address}\nfee cap  {ceiling} wei per gas\nbalance  {balance} wei\nbudget   {budget} wei")
            if balance < budget and not self.args.force:
                raise SystemExit("the deployer balance is below the budget of this run; nothing was sent")
            for role, wei in amounts.items():
                if role != "controller":
                    chain.fund(role, wei)
        self.first_block = chain.w3.eth.block_number
        self.registry = chain.deploy("controller", "FHEIFRegistry")
        self.ledger = chain.deploy("controller", "FHEIFLedger", self.registry.address)
        self.authorizer = chain.deploy("controller", "FHEIFGrantAuthorizer", self.registry.address)
        self.say(f"registry {self.registry.address}\nledger {self.ledger.address}\nauthorizer {self.authorizer.address}")
        self.check("ledger reads the deployed registry", self.chain.read(self.ledger.functions.registry()) == self.registry.address)

    def epoch_init(self, epoch):
        holders = self.holders[epoch]
        material = self.backend.ceremony(epoch, holders)
        access = {
            "fheif": "key-access/1",
            "structure": "threshold",
            "shares": "additive",
            "threshold": len(holders),
            "holders": [self.address(holder) for holder in holders],
            "lead": self.address(holders[0]),
        }
        material_hash = self.document(f"key-material-epoch-{epoch}", material)
        access_hash = self.document(f"key-access-epoch-{epoch}", access)
        return (material_hash, access_hash, len(holders), [self.address(holder) for holder in holders])

    def declare(self):
        profile = load_example("profile-test-only.json" if self.args.backend == "test-only" else "profile.json")
        descriptor = hash_document(profile)
        evaluation_class = ident(profile["evaluationClass"])
        self.send("controller", self.registry.functions.registerProfile(descriptor, evaluation_class, "example:profile"), "register profile")
        self.profile_id = keccak(encode(["bytes32", "bytes32"], [descriptor, evaluation_class]))
        stored = self.chain.read(self.registry.functions.profileOf(self.profile_id))
        self.check("profile identifier binds descriptor and evaluation class", stored[0] == descriptor and stored[1] == evaluation_class,
                   profile["evaluationClass"])

        self.say("key ceremony of epoch 1: three holders, one process each")
        init = self.epoch_init(1)
        key_context = load_example("key-context.json")
        self.send("key-admin", self.registry.functions.createKeyContext(
            self.salt, self.profile_id, hash_document(key_context), "example:key-context", init), "create key context")
        self.key_context_id = keccak(encode(
            ["uint256", "address", "address", "bytes32", "string"],
            [self.chain.chain_id, self.registry.address, self.address("key-admin"), self.salt, "key-context"]))
        epoch = self.chain.read(self.registry.functions.epochOf(self.key_context_id, 1))
        self.check("key epoch 1 is active with every holder in the quorum", EPOCH_STATUS[epoch[4]] == "ACTIVE" and epoch[2] == 3 and epoch[3] == 3)
        self.check("the controller of the key context holds no share",
                   not self.chain.read(self.registry.functions.isHolder(self.key_context_id, 1, self.address("key-admin"))))
        self.check("the executor holds no share",
                   not self.chain.read(self.registry.functions.isHolder(self.key_context_id, 1, self.address("executor"))))

        policy = load_example("policy.json")
        self.send("controller", self.registry.functions.createScope(
            self.salt, hash_document(load_example("scope.json")), "example:scope", RECORD_OPEN,
            (hash_document(policy), self.authorizer.address, 0)), "create scope")
        self.scope_id = keccak(encode(
            ["uint256", "address", "address", "bytes32", "string"],
            [self.chain.chain_id, self.registry.address, self.address("controller"), self.salt, "scope"]))
        self.send("controller", self.registry.functions.admitKeyContext(self.scope_id, self.key_context_id), "admit key context")

        for name in ("best-quote", "cap-check", "view-client", "view-supplier-a", "view-supplier-b", "view-public"):
            self.programs[name] = hash_document(load_example(f"programs/{name}.json"))
        for name, program in (("client", "view-client"), ("supplier-a", "view-supplier-a"), ("supplier-b", "view-supplier-b"),
                              ("public", "view-public"), ("audit", None)):
            program_hash = self.programs[program] if program else common.PROGRAM_IDENTITY
            output_hash = hash_document(load_example(f"views/{name}.json"))
            classes = [common.CLASS_STATE_TWO]
            self.send("controller", self.registry.functions.defineView(
                self.scope_id, program_hash, output_hash, self.key_context_id, classes), f"define view {name}")
            self.views[name] = keccak(encode(
                ["bytes32", "bytes32", "bytes32", "bytes32", "bytes32"],
                [self.scope_id, program_hash, output_hash, self.key_context_id, keccak(b"".join(classes))]))
            self.check(f"view {name} is defined under its derived identifier",
                       self.chain.read(self.registry.functions.viewOf(self.views[name]))[1] == program_hash)

        grants = [
            ("supplier-a", "submit-input", common.CLASS_QUOTE, ZERO),
            ("supplier-b", "submit-input", common.CLASS_QUOTE, ZERO),
            ("client", "submit-input", common.CLASS_CAP, ZERO),
            ("client", "request-operation", ZERO, ZERO),
            ("client", "accept-result", ZERO, ZERO),
            ("executor", "execute-operation", ZERO, ZERO),
            ("client", "request-disclosure", ZERO, self.views["client"]),
            ("client", "receive-view", ZERO, self.views["client"]),
            ("supplier-a", "request-disclosure", ZERO, self.views["supplier-a"]),
            ("supplier-a", "receive-view", ZERO, self.views["supplier-a"]),
            ("supplier-b", "request-disclosure", ZERO, self.views["supplier-b"]),
            ("supplier-b", "receive-view", ZERO, self.views["supplier-b"]),
            ("client", "request-disclosure", ZERO, self.views["public"]),
            ("public", "receive-view", ZERO, self.views["public"]),
            ("auditor", "request-disclosure", common.CLASS_STATE_TWO, self.views["audit"]),
            ("auditor", "receive-view", common.CLASS_STATE_TWO, self.views["audit"]),
            ("controller", "approve-disclosure", common.CLASS_STATE_TWO, self.views["audit"]),
            ("client", "approve-disclosure", common.CLASS_STATE_TWO, self.views["audit"]),
            ("auditor", "anchor-record", ZERO, KIND_DISCLOSURE_RECORD),
        ]
        for subject, capability, class_id, resource in grants:
            self.grant(subject, capability, class_id, resource)
        self.send("controller", self.authorizer.functions.setRequiredApprovals(
            self.scope_id, common.CLASS_STATE_TWO, self.views["audit"], 2), "require two approvals for the audit view")

    def grant(self, subject, capability, class_id, resource):
        address = AUDIENCE_PUBLIC if subject == "public" else self.address(subject)
        terms = (address, CAP[capability], class_id, resource, 0, 2**64 - 1, False)
        receipt = self.send("controller", self.authorizer.functions.grant(self.scope_id, terms), f"grant {capability} to {subject}")
        grant_id = self.authorizer.events.Granted().process_receipt(receipt)[0]["args"]["grantId"]
        self.grants[(subject, capability, bytes(resource))] = grant_id
        return grant_id

    # Objects and operations

    def submit(self, key, role, class_id, value, epoch):
        """A submitter encrypts under the joint key of the epoch, files the object and registers it."""
        path = self.backend.encrypt(role, epoch, value, self.bits)
        commitment = self.store.put_file(path)
        self.send(role, self.ledger.functions.submitInput(
            (self.scope_id, self.key_context_id, epoch, class_id, commitment, self.store.locator(commitment))), f"submit input {key}")
        object_id = keccak(encode(
            ["address", "bytes32", "bytes32", "uint32", "bytes32", "bytes32", "uint8", "bytes32", "uint256"],
            [self.ledger.address, self.scope_id, self.key_context_id, epoch, class_id, commitment, 1,
             b"\x00" * 12 + bytes.fromhex(self.address(role)[2:]), 0]))
        stored = self.chain.read(self.ledger.functions.objectOf(object_id))
        self.check(f"input {key} is an accepted object under its derived identifier", stored[5] == commitment and stored[10] == 2)
        self.objects[key] = {"id": object_id, "commitment": commitment, "epoch": epoch}
        self.send(role, self.ledger.functions.recordEvidence(
            object_id, PROP["input-well-formed"], MECH["self-declared"], ZERO, ""), f"declare input {key} well formed")

    def operation_request(self, program, view, output_class, inputs, epoch, requester="client", valid_for=None):
        return {
            "scopeId": self.scope_id,
            "policyVersion": self.version(),
            "keyContextId": self.key_context_id,
            "inputEpoch": epoch,
            "outputEpoch": epoch,
            "programHash": self.programs[program],
            "viewId": self.views[view] if view else ZERO,
            "outputClass": output_class,
            "inputs": [self.objects[key]["id"] for key in inputs],
            "requester": self.address(requester),
            "executor": self.address("executor"),
            "nonce": self.next_nonce(),
            "validUntil": self.chain.now() + (valid_for or self.window),
        }

    def operate(self, key, program, view, output_class, inputs, epoch=1, signed=False):
        """Request, blind execution, re-execution by another account, acceptance."""
        request = self.operation_request(program, view, output_class, inputs, epoch)
        as_tuple = tuple(request[field] for field in OPERATION_FIELDS)
        operation_id = self.chain.read(self.ledger.functions.hashOperationRequest(as_tuple))
        if signed:
            signable = self.chain.typed(self.ledger.address, "OperationRequest", request)
            self.check("typed-data digest computed off the ledger equals the operation identifier", self.chain.digest(signable) == operation_id)
            self.send("relayer", self.ledger.functions.requestOperationWithSignature(as_tuple, self.chain.sign("client", signable)),
                      f"relay signed request {program}")
        else:
            self.send("client", self.ledger.functions.requestOperation(as_tuple), f"request {program}")

        # The executor acts on what the ledger admitted and fetches its inputs by commitment.
        admitted = self.chain.read(self.ledger.functions.operationOf(operation_id))
        assert OPERATION_STATUS[admitted[1]] == "ADMITTED"
        input_paths = []
        for input_key in inputs:
            commitment = self.objects[input_key]["commitment"]
            assert self.store.verify(commitment)
            input_paths.append(self.store.path(commitment))
        path, report = self.backend.execute("executor", epoch, program, input_paths)
        commitment = self.store.put_file(path)
        self.send("executor", self.ledger.functions.submitResult(
            operation_id, [(commitment, self.store.locator(commitment))]), f"submit result {program}")
        object_id = self.chain.read(self.ledger.functions.operationOf(operation_id))[3][0]
        expected_id = keccak(encode(
            ["address", "bytes32", "bytes32", "uint32", "bytes32", "bytes32", "uint8", "bytes32", "uint256"],
            [self.ledger.address, self.scope_id, self.key_context_id, epoch, output_class, commitment, 2, operation_id, 0]))
        assert object_id == expected_id

        # Another account runs the same program on the same inputs in a process of its own.
        again, _ = self.backend.execute("verifier", epoch, program, input_paths)
        same = self.store.commitment_of(again) == commitment
        self.check(f"{program}: re-execution by another account gives the identical object", same,
                   f"{report.get('multiplications', 0)} multiplications")
        if same:
            self.send("verifier", self.ledger.functions.recordEvidence(
                operation_id, PROP["operation-correct"], MECH["re-execution"], commitment, ""), f"record re-execution of {program}")

        # The client accepts only on that evidence, from an account that is not the executor.
        supported = False
        for index in range(self.chain.read(self.ledger.functions.evidenceCount(operation_id))):
            item = self.chain.read(self.ledger.functions.evidenceAt(operation_id, index))
            supported |= item[0] == PROP["operation-correct"] and item[1] == MECH["re-execution"] and item[2] != self.address("executor")
        assert supported
        self.send("client", self.ledger.functions.acceptResult(operation_id), f"accept result {program}")
        stored = self.chain.read(self.ledger.functions.objectOf(object_id))
        assert stored[10] == 2 and stored[8] == request["policyVersion"]
        self.objects[key] = {"id": object_id, "commitment": commitment, "epoch": epoch, "operation": operation_id}
        return operation_id

    # Disclosures

    def disclosure_request(self, object_key, view, audience, requester, valid_for=None, epoch=None):
        item = self.objects[object_key]
        now = self.chain.now()
        return {
            "scopeId": self.scope_id,
            "objectId": item["id"],
            "viewId": self.views[view],
            "keyContextId": self.key_context_id,
            "keyEpoch": epoch or item["epoch"],
            "policyVersion": self.version(),
            "audience": AUDIENCE_PUBLIC if audience == "public" else self.address(audience),
            "deliveryKeyHash": ZERO if audience == "public" else delivery.delivery_key_hash(self.delivery[audience]),
            "requester": self.address(requester),
            "nonce": self.next_nonce(),
            "validAfter": now,
            "validUntil": now + (valid_for or self.window),
        }

    def request_disclosure(self, request, label, role=None):
        as_tuple = tuple(request[field] for field in DISCLOSURE_FIELDS)
        disclosure_id = self.chain.read(self.ledger.functions.hashDisclosureRequest(as_tuple))
        sender = role or next(r for r in ROLES if self.address(r) == request["requester"])
        self.send(sender, self.ledger.functions.requestDisclosure(as_tuple), label)
        return disclosure_id, as_tuple

    def status(self, disclosure_id):
        return DISCLOSURE_STATUS[self.chain.read(self.ledger.functions.disclosureOf(disclosure_id))[1]]

    def attest(self, disclosure_id, holder):
        """One holder asks the ledger and, if the release can proceed now, attests that it will contribute."""
        releasable, _ = self.chain.read(self.ledger.functions.isReleasable(disclosure_id))
        if not releasable:
            return False
        self.send(holder, self.ledger.functions.attestRelease(disclosure_id), f"{holder} attests release")
        return True

    def deliver(self, disclosure_id, object_key, holder, audience):
        """One holder contributes, sealed to the audience, and only once the disclosure is RELEASED: once the
        attestation that completes the quorum of the epoch is on the ledger. Before that it contributes nothing."""
        if self.status(disclosure_id) != "RELEASED":
            return None
        item = self.objects[object_key]
        index = self.holders[item["epoch"]].index(holder)
        path = self.backend.partial(holder, index, item["epoch"], self.store.path(item["commitment"]))
        data = path.read_bytes()
        if audience == "public":
            return data
        return delivery.seal(bytes(self.delivery[audience].public_key), data)

    def open_contributions(self, contributions, audience, epoch, length):
        """The audience opens what it was sent with its delivery key and combines it."""
        paths = []
        for position, sealed in enumerate(contributions):
            data = sealed if audience == "public" else delivery.open_sealed(self.delivery[audience], sealed)
            path = self.backend.scratch / f"opened-{self.next_nonce()}-{position}.part"
            path.write_bytes(data)
            paths.append(path)
        return self.backend.fuse(audience, epoch, paths, length, len(self.holders[epoch]))

    def release(self, disclosure_id, object_key, audience, length):
        """Every holder of the epoch attests; nobody contributes until the last attestation has made the
        disclosure RELEASED; then every holder contributes and the audience combines the contributions."""
        item = self.objects[object_key]
        holders = self.holders[item["epoch"]]
        self.release_trace = []
        for position, holder in enumerate(holders):
            assert self.attest(disclosure_id, holder)
            # Before the last attestation a holder that tries to contribute finds the release incomplete.
            early = self.deliver(disclosure_id, object_key, holder, audience) if position < len(holders) - 1 else None
            self.release_trace.append((self.status(disclosure_id), early is not None))
        assert self.status(disclosure_id) == "RELEASED"
        contributions = [self.deliver(disclosure_id, object_key, holder, audience) for holder in holders]
        assert all(contribution is not None for contribution in contributions)
        return self.open_contributions(contributions, audience, item["epoch"], length), contributions

    # The run

    def round_one(self):
        self.say("\n== inputs, three rounds of computation, four views ==")
        quotes = {"quote-a": 41250 % (1 << self.bits), "quote-b": 39800 % (1 << self.bits)}
        cap = 40000 % (1 << self.bits)
        self.expected = programs.reference(quotes["quote-a"], quotes["quote-b"], cap, self.bits)
        self.submit("quote-a", "supplier-a", common.CLASS_QUOTE, quotes["quote-a"], 1)
        self.submit("quote-b", "supplier-b", common.CLASS_QUOTE, quotes["quote-b"], 1)
        self.submit("cap", "client", common.CLASS_CAP, cap, 1)
        self.operate("state-1", "best-quote", None, common.CLASS_STATE_ONE, ["quote-a", "quote-b"], signed=True)
        self.operate("state-2", "cap-check", None, common.CLASS_STATE_TWO, ["state-1", "cap"])
        for name in ("client", "supplier-a", "supplier-b", "public"):
            self.operate(f"view-{name}", f"view-{name}", name, common.CLASS_VIEW, ["state-2"])
        requested = self.ledger.events.DisclosureRequested().get_logs(from_block=self.first_block, to_block=self.chain.pin)
        self.check("three rounds ran with no disclosure requested in between", len(requested) == 0 and len(self.objects) == 9)
        if self.backend.live:
            self.check("the processes that computed were given no share",
                       not (self.backend.work / "roots" / "public-only" / "holders").exists())

    def flat(self, name):
        return [bit for part in self.expected[name] for bit in part]

    def views_released(self):
        self.say("\n== each audience receives its own view ==")
        results = {}
        for name, audience, requester in (("client", "client", "client"), ("supplier-a", "supplier-a", "supplier-a"),
                                          ("supplier-b", "supplier-b", "supplier-b"), ("public", "public", "client")):
            request = self.disclosure_request(f"view-{name}", name, audience, requester)
            disclosure_id, as_tuple = self.request_disclosure(request, f"request release of {name} view")
            if name == "client":
                self.first_client_request = as_tuple
                signable = self.chain.typed(self.ledger.address, "DisclosureRequest", request)
                self.check("typed-data digest computed off the ledger equals the disclosure identifier",
                           self.chain.digest(signable) == disclosure_id)
            expected = self.flat(f"view-{name}")
            values, contributions = self.release(disclosure_id, f"view-{name}", audience, len(expected))
            results[name] = values
            self.check(f"{name} view decrypts to what the program gives on the plain inputs", values == expected, str(values))
            if name == "client":
                trace = self.release_trace
                self.check("the release completes at the third attestation and no holder contributes before",
                           [state for state, _ in trace] == ["AUTHORIZED", "AUTHORIZED", "RELEASED"]
                           and [delivered for _, delivered in trace[:2]] == [False, False], str(trace))
                partial_set = self.open_contributions(contributions[:2], "client", 1, len(expected))
                self.check("two of three contributions do not give the plaintext", partial_set != expected)
        deal, a_won = results["client"][0], results["client"][1]
        price = sum(bit << i for i, bit in enumerate(results["client"][2:]))
        self.say(f"client learns: deal={deal}, winner={'A' if a_won else 'B'}, price={price}")
        self.say(f"supplier A learns: won={results['supplier-a'][0]}; supplier B learns: won={results['supplier-b'][0]}; public learns: deal={results['public'][0]}")
        self.send("client", self.ledger.functions.recordEvidence(
            self.objects["view-client"]["id"], PROP["decryption-correct"], MECH["none"], ZERO, ""),
            "state that no proof of correct decryption exists")

    def refusals(self):
        self.say("\n== requests outside their context are refused ==")
        ledger = self.ledger.functions
        request = self.disclosure_request("view-client", "client", "supplier-b", "supplier-b")
        self.refused("a supplier asks for the client view", "supplier-b",
                     ledger.requestDisclosure(tuple(request[f] for f in DISCLOSURE_FIELDS)), "NotAuthorized")
        self.refused("a used request is replayed", "client", ledger.requestDisclosure(self.first_client_request), "RequestAlreadyUsed")
        request = self.disclosure_request("view-client", "public", "public", "client")
        self.refused("the client view object is asked for under the public view", "client",
                     ledger.requestDisclosure(tuple(request[f] for f in DISCLOSURE_FIELDS)), "ViewMismatch")
        request = self.disclosure_request("state-2", "client", "client", "client")
        self.refused("the whole state is asked for under the client view", "client",
                     ledger.requestDisclosure(tuple(request[f] for f in DISCLOSURE_FIELDS)), "ViewMismatch")
        request = self.disclosure_request("view-client", "client", "client", "client")
        request["policyVersion"] += 1
        self.refused("a request names a policy version that is not in force", "client",
                     ledger.requestDisclosure(tuple(request[f] for f in DISCLOSURE_FIELDS)), "PolicyVersionMismatch")
        request = self.disclosure_request("view-client", "client", "client", "client", epoch=2)
        self.refused("a request names another key epoch than the object's", "client",
                     ledger.requestDisclosure(tuple(request[f] for f in DISCLOSURE_FIELDS)), "KeyContextMismatch")
        request = self.disclosure_request("view-client", "client", "client", "client")
        request["keyContextId"] = keccak(b"another key context")
        self.refused("a request names another key context than the object's", "client",
                     ledger.requestDisclosure(tuple(request[f] for f in DISCLOSURE_FIELDS)), "KeyContextMismatch")

        # A second scope whose controller grants itself everything still cannot reach an object of this one.
        other_salt = keccak(self.salt + b"other")
        self.send("relayer", self.registry.functions.createScope(
            other_salt, hash_document(load_example("scope.json")), "example:other-scope", RECORD_OPEN,
            (hash_document(load_example("policy.json")), self.authorizer.address, 0)), "create a second scope")
        other_scope = keccak(encode(
            ["uint256", "address", "address", "bytes32", "string"],
            [self.chain.chain_id, self.registry.address, self.address("relayer"), other_salt, "scope"]))
        self.send("relayer", self.registry.functions.admitKeyContext(other_scope, self.key_context_id), "second scope admits the key context")
        for capability in ("request-disclosure", "receive-view", "request-operation"):
            self.send("relayer", self.authorizer.functions.grant(
                other_scope, (self.address("relayer"), CAP[capability], ZERO, ZERO, 0, 2**64 - 1, False)), f"second scope grants itself {capability}")
        request = self.disclosure_request("state-2", "audit", "auditor", "auditor")
        request.update(scopeId=other_scope, policyVersion=1, audience=self.address("relayer"), requester=self.address("relayer"))
        self.refused("another scope asks for an object of this scope", "relayer",
                     ledger.requestDisclosure(tuple(request[f] for f in DISCLOSURE_FIELDS)), "ObjectScopeMismatch")
        operation = self.operation_request("view-public", None, common.CLASS_VIEW, ["state-2"], 1, requester="relayer")
        operation.update(scopeId=other_scope, policyVersion=1)
        self.refused("another scope asks to compute on an object of this scope", "relayer",
                     ledger.requestOperation(tuple(operation[f] for f in OPERATION_FIELDS)), "ObjectScopeMismatch")

        request = self.disclosure_request("view-client", "client", "client", "client")
        signable = self.chain.typed(self.ledger.address, "DisclosureRequest", request)
        self.refused("a request carries the signature of another account", "relayer",
                     ledger.requestDisclosureWithSignature(tuple(request[f] for f in DISCLOSURE_FIELDS), self.chain.sign("supplier-b", signable)),
                     "InvalidSignature")
        request = self.disclosure_request("view-client", "client", "executor", "executor")
        self.refused("the executor asks for the client view", "executor",
                     ledger.requestDisclosure(tuple(request[f] for f in DISCLOSURE_FIELDS)), "NotAuthorized")

    def release_time(self):
        self.say("\n== authority is checked again when the release happens ==")
        ledger = self.ledger.functions
        expected = self.flat("state-2")

        # Audit view: two approvals, then a revocation after the first contribution.
        request = self.disclosure_request("state-2", "audit", "auditor", "auditor")
        disclosure_id, _ = self.request_disclosure(request, "auditor requests the state as it is")
        self.check("the audit release waits for its approvals", self.status(disclosure_id) == "REQUESTED")
        self.refused("a holder cannot attest before the approvals", "supplier-a", ledger.attestRelease(disclosure_id), "InvalidState")
        self.send("controller", ledger.approveDisclosure(disclosure_id), "controller approves the audit release")
        self.send("client", ledger.approveDisclosure(disclosure_id), "client approves the audit release")
        self.check("two approvals authorize the audit release", self.status(disclosure_id) == "AUTHORIZED")
        attested = self.attest(disclosure_id, "supplier-a")
        early = self.deliver(disclosure_id, "state-2", "supplier-a", "auditor")
        self.check("the first holder attests and contributes nothing while the release is incomplete",
                   attested and early is None and self.status(disclosure_id) == "AUTHORIZED")
        revoked = self.grants[("auditor", "receive-view", bytes(self.views["audit"]))]
        self.send("controller", self.authorizer.functions.revoke(revoked), "controller revokes the auditor's grant")
        self.refused("after the revocation the next holder's attestation is refused", "supplier-b",
                     ledger.attestRelease(disclosure_id), "NotReleasable", "not-authorized")
        withheld = self.attest(disclosure_id, "supplier-b")
        self.check("the next holder asks the ledger and does not attest", withheld is False)
        self.send("relayer", ledger.refuseDisclosure(disclosure_id, ZERO), "anybody closes the stopped release")
        self.check("the stopped release ends refused and is never released", self.status(disclosure_id) == "REFUSED")
        delivered = [self.deliver(disclosure_id, "state-2", holder, "auditor") for holder in self.holders[1]]
        self.check("no holder contributed, so the auditor holds nothing", delivered == [None, None, None])

        # Granted again and asked again, the audit release goes through.
        self.grant("auditor", "receive-view", common.CLASS_STATE_TWO, self.views["audit"])
        request = self.disclosure_request("state-2", "audit", "auditor", "auditor")
        disclosure_id, _ = self.request_disclosure(request, "auditor requests again")
        self.send("controller", ledger.approveDisclosure(disclosure_id), "controller approves")
        self.send("client", ledger.approveDisclosure(disclosure_id), "client approves")
        values, _ = self.release(disclosure_id, "state-2", "auditor", 1)
        self.check("the auditor receives the state as it is", values == expected, str(values))

        # Expiry between the first attestation and the second.
        request = self.disclosure_request("view-supplier-a", "supplier-a", "supplier-a", "supplier-a", valid_for=self.short)
        disclosure_id, _ = self.request_disclosure(request, "supplier A requests its view with a short window")
        self.attest(disclosure_id, "supplier-a")
        self.chain.advance(self.short + 5)
        self.refused("after the window the next holder's attestation is refused", "supplier-b",
                     ledger.attestRelease(disclosure_id), "NotReleasable", "expired")
        self.send("relayer", ledger.expireDisclosure(disclosure_id), "anybody marks the request expired")
        self.check("the request ends expired", self.status(disclosure_id) == "EXPIRED")
        self.check("the holder that attested contributed nothing to the expired request",
                   self.deliver(disclosure_id, "view-supplier-a", "supplier-a", "supplier-a") is None)

        # Pause and resume.
        request = self.disclosure_request("view-public", "public", "public", "client")
        disclosure_id, _ = self.request_disclosure(request, "client requests the public view again")
        self.send("controller", self.registry.functions.pauseScope(self.scope_id), "pause the scope")
        self.refused("while paused a holder's attestation is refused", "supplier-a",
                     ledger.attestRelease(disclosure_id), "NotReleasable", "scope-paused")
        self.refused("while paused no input is accepted", "supplier-a", ledger.submitInput(
            (self.scope_id, self.key_context_id, 1, common.CLASS_QUOTE, keccak(b"x"), "")), "ScopeNotActive")
        self.refused("a pause is no ground to close the request", "relayer", ledger.refuseDisclosure(disclosure_id, ZERO), "StillReleasable")
        self.send("controller", self.registry.functions.resumeScope(self.scope_id), "resume the scope")
        values, _ = self.release(disclosure_id, "view-public", "public", 1)
        self.check("after the resume the same request is released", values == self.flat("view-public"))

    def policy_update(self):
        self.say("\n== a policy update with requests in flight ==")
        ledger = self.ledger.functions
        operation = self.operation_request("view-public", "public", common.CLASS_VIEW, ["state-2"], 1)
        as_tuple = tuple(operation[f] for f in OPERATION_FIELDS)
        operation_id = self.chain.read(ledger.hashOperationRequest(as_tuple))
        self.send("client", ledger.requestOperation(as_tuple), "request an operation under version 1")
        request = self.disclosure_request("view-client", "client", "client", "client")
        disclosure_id, _ = self.request_disclosure(request, "request a release under version 1")

        self.send("controller", self.registry.functions.updatePolicy(
            self.scope_id, (self.document("policy-version-2", dict(load_example("policy.json"), note="version 2: same rules, re-stated")),
                            self.authorizer.address, 0)), "activate policy version 2")
        self.check("policy version 2 is in force", self.version() == 2)
        self.refused("the operation admitted under version 1 can no longer take a result", "executor",
                     ledger.submitResult(operation_id, [(keccak(b"late"), "")]), "PolicyVersionMismatch")
        self.send("relayer", ledger.expireOperation(operation_id), "anybody ends the stranded operation")
        self.check("the stranded operation ends expired", OPERATION_STATUS[self.chain.read(ledger.operationOf(operation_id))[1]] == "EXPIRED")
        self.refused("the release requested under version 1 can no longer proceed", "supplier-a",
                     ledger.attestRelease(disclosure_id), "NotReleasable", "policy-superseded")
        self.send("relayer", ledger.refuseDisclosure(disclosure_id, ZERO), "anybody closes the stranded release")
        self.check("the stranded release ends refused", self.status(disclosure_id) == "REFUSED")

    def rotation(self):
        self.say("\n== supplier B leaves; a new key epoch without it ==")
        ledger = self.ledger.functions
        for capability, resource in (("submit-input", ZERO), ("request-disclosure", self.views["supplier-b"]), ("receive-view", self.views["supplier-b"])):
            self.send("controller", self.authorizer.functions.revoke(self.grants[("supplier-b", capability, bytes(resource))]),
                      f"revoke {capability} of supplier B")
        self.say("key ceremony of epoch 2: supplier A, client, supplier D")
        init = self.epoch_init(2)
        self.send("key-admin", self.registry.functions.openEpoch(self.key_context_id, init, 1), "open key epoch 2, earlier objects retained")
        one = self.chain.read(self.registry.functions.epochOf(self.key_context_id, 1))
        two = self.chain.read(self.registry.functions.epochOf(self.key_context_id, 2))
        self.check("epoch 1 is retired and epoch 2 is active with other key material",
                   EPOCH_STATUS[one[4]] == "RETIRED" and EPOCH_STATUS[two[4]] == "ACTIVE" and one[0] != two[0])
        self.check("supplier B is a holder of epoch 1 and not of epoch 2",
                   self.chain.read(self.registry.functions.isHolder(self.key_context_id, 1, self.address("supplier-b")))
                   and not self.chain.read(self.registry.functions.isHolder(self.key_context_id, 2, self.address("supplier-b"))))
        for subject, capability, resource in (("supplier-d", "submit-input", ZERO), ("supplier-d", "request-disclosure", self.views["supplier-b"]),
                                              ("supplier-d", "receive-view", self.views["supplier-b"])):
            self.grant(subject, capability, common.CLASS_QUOTE if capability == "submit-input" else ZERO, resource)

        self.refused("nothing new is accepted under the retired epoch", "supplier-a", ledger.submitInput(
            (self.scope_id, self.key_context_id, 1, common.CLASS_QUOTE, keccak(b"y"), "")), "EpochNotUsable")
        self.refused("supplier B submits nothing any more", "supplier-b", ledger.submitInput(
            (self.scope_id, self.key_context_id, 2, common.CLASS_QUOTE, keccak(b"z"), "")), "NotAuthorized")

        # What the shares of epoch 1 are worth against an object of epoch 2.
        probe_value = 12345 % (1 << self.bits)
        probe = self.backend.encrypt("supplier-a", 2, probe_value, self.bits)
        probe_bits = [(probe_value >> i) & 1 for i in range(self.bits)]
        try:
            old_parts = [self.backend.partial(holder, index, 1, probe) for index, holder in enumerate(self.holders[1])]
            with_old = self.backend.fuse("supplier-b", 1, old_parts, 1, 3)
        except RuntimeError as error:
            with_old = None
            self.say(f"shares of epoch 1 against an object of epoch 2: {str(error)[:80]}")
        self.check("all three shares of epoch 1 together do not open an object of epoch 2", with_old != probe_bits)
        new_parts = [self.backend.partial(holder, index, 2, probe) for index, holder in enumerate(self.holders[2])]
        self.check("the shares of epoch 2 open it", self.backend.fuse("client", 2, new_parts, 1, 3) == probe_bits)

        # An object of epoch 1 stays under epoch 1: its release still needs supplier B's share.
        request = self.disclosure_request("view-client", "client", "client", "client")
        disclosure_id, _ = self.request_disclosure(request, "client requests an epoch 1 view after the change of epoch")
        self.refused("a holder of epoch 2 only cannot attest for an object of epoch 1", "supplier-d",
                     ledger.attestRelease(disclosure_id), "NotKeyHolder")
        values, _ = self.release(disclosure_id, "view-client", "client", self.bits + 2)
        self.check("an object of epoch 1 is released by the holders of epoch 1, supplier B among them",
                   values == self.flat("view-client"))

        # A full round under epoch 2 with supplier D, here with no deal.
        quote_a, quote_d, cap = 30500 % (1 << self.bits), 31000 % (1 << self.bits), 30000 % (1 << self.bits)
        expected = programs.reference(quote_a, quote_d, cap, self.bits)
        self.submit("quote-a-2", "supplier-a", common.CLASS_QUOTE, quote_a, 2)
        self.submit("quote-d-2", "supplier-d", common.CLASS_QUOTE, quote_d, 2)
        self.submit("cap-2", "client", common.CLASS_CAP, cap, 2)
        self.operate("state-1-2", "best-quote", None, common.CLASS_STATE_ONE, ["quote-a-2", "quote-d-2"], epoch=2)
        self.operate("state-2-2", "cap-check", None, common.CLASS_STATE_TWO, ["state-1-2", "cap-2"], epoch=2)
        self.operate("view-client-2", "view-client", "client", common.CLASS_VIEW, ["state-2-2"], epoch=2)
        operation = self.operation_request("cap-check", None, common.CLASS_STATE_TWO, ["state-1", "cap-2"], 2)
        self.refused("objects of two epochs are not computed on together", "client",
                     ledger.requestOperation(tuple(operation[f] for f in OPERATION_FIELDS)), "KeyContextMismatch")
        request = self.disclosure_request("view-client-2", "client", "client", "client")
        disclosure_id, _ = self.request_disclosure(request, "client requests the epoch 2 view")
        self.refused("supplier B cannot attest for an object of epoch 2", "supplier-b", ledger.attestRelease(disclosure_id), "NotKeyHolder")
        values, _ = self.release(disclosure_id, "view-client-2", "client", self.bits + 2)
        want = [bit for part in expected["view-client"] for bit in part]
        self.check("the epoch 2 round ends in no deal and the client view shows nothing else", values == want and not any(values), str(values))

        # The earlier epoch is revoked: its objects stay where they are and nothing proceeds under it.
        self.send("key-admin", self.registry.functions.revokeEpoch(self.key_context_id, 1), "revoke key epoch 1")
        request = self.disclosure_request("view-client", "client", "client", "client")
        self.refused("after the revocation no object of epoch 1 is released", "client",
                     ledger.requestDisclosure(tuple(request[f] for f in DISCLOSURE_FIELDS)), "EpochNotUsable")

    def committed_record(self):
        self.say("\n== a record kept off the ledger, anchored by commitment ==")
        record = {"fheif": "disclosure-record/1", "note": "kept by the parties; the ledger holds its commitment only", "run": self.run_tag}
        record_hash = hash_document(record)
        salt = os.urandom(32)
        commitment = keccak(encode(["bytes32", "bytes32"], [record_hash, salt]))
        self.send("auditor", self.ledger.functions.anchorRecord(self.scope_id, KIND_DISCLOSURE_RECORD, commitment), "anchor a committed record")
        self.check("the commitment opens with its salt and with no other",
                   self.chain.read(self.ledger.functions.verifyRecordOpening(commitment, record_hash, salt))
                   and not self.chain.read(self.ledger.functions.verifyRecordOpening(commitment, record_hash, keccak(salt))))
        self.refused("an account without the capability anchors nothing", "relayer",
                     self.ledger.functions.anchorRecord(self.scope_id, KIND_DISCLOSURE_RECORD, keccak(b"c")), "NotAuthorized")

    def write(self, started):
        roles = sorted({call["role"] for call in self.backend.calls})
        kind = self.args.backend
        homomorphic = kind == "openfhe"
        described = {
            "openfhe": "OpenFHE threshold BFV over bits",
            "test-only": "TEST ONLY, NOT CONFIDENTIAL: plain bits",
            "recorded": "RECORDED: the steps of an earlier run are replayed and nothing is computed in this run",
        }[kind]
        self.chain.sweep()
        artifacts = {"fheif": "artifacts/1", "run": self.run_tag, "backend": described, "bits": self.bits,
                     "gasUsed": sum(t["gasUsed"] for t in self.chain.transactions), "steps": self.backend.steps}
        if self.backend.live:
            (self.out / "artifacts.json").write_text(json.dumps(artifacts, indent=1) + "\n")
        evidence = {
            "fheif": "evidence/1",
            "run": self.run_tag,
            "chainId": self.chain.chain_id,
            "backend": described,
            "recordedFrom": getattr(self.backend, "source", None),
            "bits": self.bits,
            "contracts": {"registry": self.registry.address, "ledger": self.ledger.address, "authorizer": self.authorizer.address},
            "accounts": {role: self.address(role) for role in ROLES},
            "identifiers": {
                "profile": hex32(self.profile_id),
                "keyContext": hex32(self.key_context_id),
                "scope": hex32(self.scope_id),
                "views": {name: hex32(value) for name, value in self.views.items()},
                "programs": {name: hex32(value) for name, value in self.programs.items()},
                "objects": {key: {"id": hex32(item["id"]), "commitment": hex32(item["commitment"]), "keyEpoch": item["epoch"]}
                            for key, item in self.objects.items()},
            },
            "checks": self.checks,
            "summary": {
                "checks": len(self.checks),
                "passed": sum(1 for c in self.checks if c["passed"]),
                "transactions": len(self.chain.transactions),
                "gasUsed": sum(t["gasUsed"] for t in self.chain.transactions),
                "feeWei": str(sum(int(t["feeWei"]) for t in self.chain.transactions)),
                "firstBlock": min(t["block"] for t in self.chain.transactions),
                "lastBlock": max(t["block"] for t in self.chain.transactions),
                "processes": len(self.backend.calls),
                "seconds": round(time.time() - started),
            },
            "scopeOfTheEvidence": self.scope_of_evidence(kind, roles),
            "transactions": self.chain.transactions,
            "funding": self.chain.funding,
        }
        (self.out / "evidence.json").write_text(json.dumps(evidence, indent=2) + "\n")
        self.say(f"\n{evidence['summary']['passed']} of {evidence['summary']['checks']} checks passed, "
                 f"{evidence['summary']['transactions']} transactions, {evidence['summary']['gasUsed']} gas, "
                 f"{evidence['summary']['processes']} role processes, {evidence['summary']['seconds']} s")
        self.say(f"evidence written to {self.out / 'evidence.json'}")

    def scope_of_evidence(self, kind, roles):
        homomorphic = kind == "openfhe"
        if kind == "recorded":
            return {
                "shows": [
                    "the ledger admitted, refused, authorized and released exactly as the specification states, on this chain",
                    "the commitments on this ledger are those of the objects of the recorded run",
                ],
                "doesNotShow": [
                    "any computation, encryption or decryption in this run: every such step was replayed from the recorded run",
                    "that a holder contributed after its attestation on this ledger: contributions are those of the recorded run",
                    "what the recorded run itself does not show; see its own evidence",
                ],
                "roleProcesses": [],
            }
        return {
                "shows": [
                    "the ledger admitted, refused, authorized and released exactly as the specification states",
                    "every computation ran on ciphertexts in a process that had the public evaluation key and no share" if homomorphic
                    else "the flow of requests and records; nothing about confidentiality",
                    "no party ever held the whole key: shares were generated and used one holder per process" if homomorphic
                    else "not applicable to the test-only backend",
                    "a release needed a contribution of every holder of the epoch of the object",
                ],
                "doesNotShow": [
                    "separation of roles by host or network: all processes ran on one machine under one user",
                    "that an input was well formed: submitters declared it and nothing proved it",
                    "that a partial decryption was computed correctly: no proof exists in this profile",
                    "that no decryption happened outside the recorded path",
                    "conversion of objects between key epochs: the ledger rule is tested, no backend performed one",
                ],
                "roleProcesses": roles,
        }


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--rpc", default="http://127.0.0.1:8545")
    parser.add_argument("--out", default="deployments/anvil")
    parser.add_argument("--work", default="work")
    parser.add_argument("--backend", choices=["openfhe", "test-only", "recorded"], default="openfhe")
    parser.add_argument("--artifacts", default=None, help="artifacts.json of a live run, for the recorded backend")
    parser.add_argument("--bits", type=int, default=16)
    parser.add_argument("--run-tag", default=None)
    parser.add_argument("--short-window", type=int, default=None, help="seconds of the request that is left to expire")
    parser.add_argument("--force", action="store_true", help="start even if the deployer holds less than the budget")
    parser.add_argument("--rehearse", action="store_true",
                        help="treat a local test chain as a public one: wait for time to pass, top up and return balances")
    args = parser.parse_args()

    started = time.time()
    loop = Loop(args)
    if args.backend == "test-only":
        loop.say("TEST ONLY. NOT CONFIDENTIAL. This run exercises the flow and protects nothing.")
    if args.backend == "recorded":
        loop.say(f"RECORDED. The steps of run {loop.backend.source['run']} are replayed; nothing is computed in this run.")
    loop.deploy()
    loop.declare()
    loop.round_one()
    loop.views_released()
    loop.refusals()
    loop.release_time()
    loop.policy_update()
    loop.rotation()
    loop.committed_record()
    loop.write(started)
    sys.exit(1 if loop.failed else 0)


if __name__ == "__main__":
    main()

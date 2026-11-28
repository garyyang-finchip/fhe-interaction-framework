#!/usr/bin/env python3
# SPDX-License-Identifier: CC0-1.0
"""Conformance cases of a backend, run without a ledger.

    python3.12 backend/conformance.py --backend openfhe --bits 8

They check what the ledger cannot: that the programs compute what their documents state, that a
view output holds its layout and nothing else, that shares behave as the key context declares, and
that what does not belong together is refused rather than converted. With the test-only backend the
cases exercise the same commands and show nothing about confidentiality.
"""

import argparse
import json
import pathlib
import sys
import tempfile
import time

from eth_utils import keccak

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

from fheif import programs  # noqa: E402
from fheif.roles import Backend  # noqa: E402

HOLDERS = {1: ["holder-1", "holder-2", "holder-3"], 2: ["holder-1", "holder-3", "holder-4"]}


class Cases:
    def __init__(self, backend, bits):
        self.backend = backend
        self.bits = bits
        self.results = []

    def check(self, name, passed, detail=""):
        self.results.append({"case": name, "passed": bool(passed), "detail": detail})
        print(("PASS  " if passed else "FAIL  ") + name + (f"  [{detail}]" if detail else ""), flush=True)

    def decrypt(self, path, epoch, length, holders=None, share_epoch=None):
        holders = holders if holders is not None else HOLDERS[epoch]
        parts = []
        for holder in holders:
            index = HOLDERS[share_epoch or epoch].index(holder)
            parts.append(self.backend.partial(holder, index, share_epoch or epoch, path))
        return self.backend.fuse("recipient", share_epoch or epoch, parts, length, len(HOLDERS[epoch]))

    def refuses(self, name, action):
        try:
            action()
        except RuntimeError as error:
            self.check(name, True, str(error).splitlines()[-1][-70:])
        else:
            self.check(name, False, "it was not refused")

    def run(self):
        top = (1 << self.bits) - 1
        self.backend.ceremony(1, HOLDERS[1])
        vectors = [(top - 5, top - 9, top - 7), (3, 9, 200), (7, 7, 7), (90, 80, 79), (0, top, 0), (top, top, top)]
        first = None
        for a, b, cap in vectors:
            expected = programs.reference(a, b, cap, self.bits)
            qa = self.backend.encrypt("submitter", 1, a, self.bits)
            qb = self.backend.encrypt("submitter", 1, b, self.bits)
            qc = self.backend.encrypt("submitter", 1, cap, self.bits)
            one, _ = self.backend.execute("executor", 1, "best-quote", [qa, qb])
            two, _ = self.backend.execute("executor", 1, "cap-check", [one, qc])
            got = {"state-2": self.decrypt(two, 1, 1)}
            views = {}
            for name in ("view-client", "view-supplier-a", "view-supplier-b", "view-public"):
                views[name], _ = self.backend.execute("executor", 1, name, [two])
                got[name] = self.decrypt(views[name], 1, len(expected[name][0]))
            same = all(got[name] == [bit for part in expected[name] for bit in part] for name in got)
            self.check(f"programs give the plain result for quotes {a}, {b} and cap {cap}", same,
                       f"deal {expected['view-public'][0][0]}")
            if first is None:
                first = {"two": two, "inputs": [one, qc], "views": views, "expected": expected, "quote": qa}

        # A view output holds its layout and nothing else.
        for name, path in first["views"].items():
            layout = len(first["expected"][name][0])
            wide = self.decrypt(path, 1, layout + 16)
            self.check(f"{name}: one ciphertext, zero beyond its layout", wide[:layout] == first["expected"][name][0] and not any(wide[layout:]))

        # Re-execution in another process: the comparison the profile declares.
        again, _ = self.backend.execute("verifier", 1, "cap-check", first["inputs"])
        self.check("re-execution gives identical bytes", keccak(again.read_bytes()) == keccak(first["two"].read_bytes()))

        # Shares.
        expected_client = first["expected"]["view-client"][0]
        client_view = first["views"]["view-client"]
        self.check("fewer than all shares do not give the plaintext",
                   self.decrypt(client_view, 1, len(expected_client), holders=HOLDERS[1][:2]) != expected_client)
        self.backend.ceremony(2, HOLDERS[2])
        self.check("the key material of the second epoch differs from the first",
                   (self.backend.work / "public/epoch-1/joint-pk.bin").read_bytes() != (self.backend.work / "public/epoch-2/joint-pk.bin").read_bytes())
        newer = self.backend.encrypt("submitter", 2, 5, self.bits)
        plain = [(5 >> i) & 1 for i in range(self.bits)]
        try:
            crossed = self.decrypt(newer, 1, 1, share_epoch=1)
        except RuntimeError:
            crossed = None
        self.check("shares of the first epoch do not open an object of the second", crossed != plain)
        self.check("shares of the second epoch open it", self.decrypt(newer, 2, 1) == plain)
        try:
            mixed, _ = self.backend.execute("executor", 2, "best-quote", [first["quote"], newer])
            crossed = self.decrypt(mixed, 2, 1)
            want = [bit for part in programs.reference(vectors[0][0], 5, 0, self.bits)["state-1"] for bit in part]
            self.check("objects of two epochs computed together give no meaningful result", crossed != want)
        except RuntimeError as error:
            self.check("objects of two epochs are refused together", True, str(error).splitlines()[-1][-70:])

        # What does not belong is refused.
        self.refuses("a value outside the declared range is refused at encryption",
                     lambda: self.backend.encrypt("submitter", 1, 1 << self.bits, self.bits))
        self.refuses("an unknown program is refused", lambda: self.backend.execute("executor", 1, "no-such-program", [first["two"]]))
        self.refuses("a program is refused the wrong number of inputs", lambda: self.backend.execute("executor", 1, "cap-check", [first["two"]]))
        foreign = self.backend.scratch / "foreign.bin"
        foreign.write_bytes(b"an object of some other profile")
        self.refuses("an object of another profile is refused, not converted",
                     lambda: self.backend.execute("executor", 1, "view-public", [foreign]))

        # Who was given what.
        roots = self.backend.work / "roots"
        self.check("the executor's process was given no share", not (roots / "public-only" / "holders").exists())
        own_only = all(sorted(p.name for p in (roots / holder / "holders").iterdir()) == [holder]
                       for holder in {h for hs in HOLDERS.values() for h in hs})
        self.check("each holder's process was given its own shares only", own_only)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--backend", choices=["openfhe", "test-only"], default="openfhe")
    parser.add_argument("--bits", type=int, default=8)
    parser.add_argument("--work", default=None)
    parser.add_argument("--report", default=None)
    args = parser.parse_args()
    started = time.time()
    work = args.work or tempfile.mkdtemp(prefix="fheif-conformance-")
    if args.backend != "openfhe":
        print("TEST ONLY. NOT CONFIDENTIAL. These cases exercise the commands and protect nothing.")
    cases = Cases(Backend(work, args.backend), args.bits)
    cases.run()
    passed = sum(1 for item in cases.results if item["passed"])
    print(f"{passed} of {len(cases.results)} cases passed in {round(time.time() - started)} s")
    if args.report:
        pathlib.Path(args.report).write_text(json.dumps({
            "fheif": "backend-conformance/1", "backend": args.backend, "bits": args.bits, "cases": cases.results}, indent=2) + "\n")
    sys.exit(0 if passed == len(cases.results) else 1)


if __name__ == "__main__":
    main()

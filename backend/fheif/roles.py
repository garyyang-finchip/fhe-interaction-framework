# SPDX-License-Identifier: CC0-1.0
"""Runs each role's step as its own process and keeps a log of who ran what."""

import json
import os
import pathlib
import subprocess
import sys
import tempfile
import time

from eth_utils import keccak

from . import programs

BACKEND_DIR = pathlib.Path(__file__).resolve().parents[1]
MODULES = {"openfhe": "fheif.worker", "test-only": "fheif.testonly"}
# Commands that read public material only.
SHARELESS = {"context", "evalsum", "evalmult", "encrypt", "execute", "fuse"}


class Backend:
    live = True

    def __init__(self, work, kind="openfhe"):
        self.kind = kind
        self.module = MODULES[kind]
        self.steps = []
        self.work = pathlib.Path(work).resolve()
        self.work.mkdir(parents=True, exist_ok=True)
        self.scratch = pathlib.Path(tempfile.mkdtemp(prefix="objects-", dir=self.work))
        self.calls = []
        self._counter = 0

    def root(self, command, holder=None):
        """The directory a process is given. A command that needs no share gets a root that holds
        the public material only. A holder's command gets a root that holds the public material and
        that holder's own shares, and no other holder's."""
        (self.work / "public").mkdir(parents=True, exist_ok=True)
        if command in SHARELESS:
            root = self.work / "roots" / "public-only"
        else:
            root = self.work / "roots" / holder
            own = self.work / "holders" / holder
            own.mkdir(parents=True, exist_ok=True)
            (root / "holders").mkdir(parents=True, exist_ok=True)
            if not (root / "holders" / holder).exists():
                os.symlink(own, root / "holders" / holder)
        root.mkdir(parents=True, exist_ok=True)
        if not (root / "public").exists():
            os.symlink(self.work / "public", root / "public")
        return root

    def run(self, role, command, **options):
        argv = [sys.executable, "-m", self.module, command, "--work", str(self.root(command, options.get("holder")))]
        for key, value in options.items():
            argv.append("--" + key.replace("_", "-"))
            argv.extend(str(item) for item in value) if isinstance(value, (list, tuple)) else argv.append(str(value))
        environment = dict(os.environ)
        environment["PYTHONPATH"] = os.pathsep.join([str(BACKEND_DIR)] + [p for p in sys.path if p])
        started = time.time()
        completed = subprocess.run(argv, capture_output=True, text=True, env=environment, cwd=BACKEND_DIR)
        if completed.returncode != 0:
            raise RuntimeError(f"{role} {command} failed: {completed.stderr.strip()[-400:]}")
        self.calls.append({"role": role, "command": command, "pid": "own process", "seconds": round(time.time() - started, 2)})
        return json.loads(completed.stdout)

    def _fresh(self, suffix):
        self._counter += 1
        return self.scratch / f"{self._counter:04d}-{suffix}"

    def _note(self, method, **result):
        self.steps.append(dict(method=method, **result))

    def ceremony(self, epoch, holders):
        """The holders of an epoch generate the joint key. Returns the manifest of its public material."""
        self.run("coordinator", "context", epoch=epoch, depth=programs.DEPTH)
        for index, holder in enumerate(holders):
            self.run(holder, "keygen", epoch=epoch, holder=holder, index=index)
        self.run("coordinator", "evalsum", epoch=epoch, count=len(holders))
        for index, holder in enumerate(holders):
            self.run(holder, "evalprod", epoch=epoch, holder=holder, index=index)
        self.run("coordinator", "evalmult", epoch=epoch, count=len(holders))
        public = self.work / "public" / f"epoch-{epoch}"
        manifest = {
            "fheif": "key-material/1",
            "context": "0x" + keccak((public / "context.bin").read_bytes()).hex(),
            "jointPublicKey": "0x" + keccak((public / "joint-pk.bin").read_bytes()).hex(),
            "evaluationKey": "0x" + keccak((public / "evalmult.bin").read_bytes()).hex(),
        }
        self._note("ceremony", manifest=manifest)
        return manifest

    def _object(self, method, role, out, **options):
        try:
            report = self.run(role, **options, out=out)
        except RuntimeError as error:
            self._note(method, error=str(error)[-200:])
            raise
        self._note(method, commitment=keccak(out.read_bytes()).hex(), report=report)
        return report

    def encrypt(self, role, epoch, value, bits):
        out = self._fresh("input.bin")
        self._object("encrypt", role, out, command="encrypt", epoch=epoch, value=value, bits=bits)
        return out

    def execute(self, role, epoch, program, inputs):
        out = self._fresh(f"{program}.bin")
        report = self._object("execute", role, out, command="execute", epoch=epoch, program=program, inputs=[str(p) for p in inputs])
        return out, report

    def partial(self, holder, index, epoch, object_path):
        out = self._fresh(f"{holder}.part")
        self._object("partial", holder, out, command="partial", epoch=epoch, holder=holder, index=index, object=object_path)
        return out

    def fuse(self, role, epoch, partials, length, count):
        report = self.run(role, "fuse", epoch=epoch, partials=[str(p) for p in partials], length=length, count=count)
        values = report.get("values")
        values = None if values is None else [bit for part in values for bit in part]
        self._note("fuse", values=values)
        return values


class RecordedBackend:
    """Replays the steps of an earlier run of a live backend, in order, without computing anything.

    It lets the ledger part of the matching case run on a host that has no encryption library. An
    object is a stub that carries the commitment of the object of the recorded run. What a run with
    this backend shows is what the ledger did; the cryptography is that of the recorded run.
    """

    live = False
    kind = "recorded"

    def __init__(self, work, artifacts):
        document = json.loads(pathlib.Path(artifacts).read_text())
        self.source = {key: document[key] for key in ("run", "backend", "bits", "gasUsed")}
        self.recorded = document["steps"]
        self.position = 0
        self.steps = []
        self.calls = []
        self.work = pathlib.Path(work).resolve()
        self.work.mkdir(parents=True, exist_ok=True)
        self.scratch = pathlib.Path(tempfile.mkdtemp(prefix="objects-", dir=self.work))

    def _next(self, method):
        if self.position >= len(self.recorded) or self.recorded[self.position]["method"] != method:
            raise SystemExit(f"this run departs from the recorded one at step {self.position}: {method}")
        step = self.recorded[self.position]
        self.position += 1
        self.steps.append(step)
        if "error" in step:
            raise RuntimeError(step["error"])
        return step

    def _stub(self, step, suffix):
        from .store import STUB
        path = self.scratch / f"{self.position:04d}-{suffix}"
        path.write_bytes(STUB + step["commitment"].encode())
        return path

    def ceremony(self, epoch, holders):
        return self._next("ceremony")["manifest"]

    def encrypt(self, role, epoch, value, bits):
        return self._stub(self._next("encrypt"), "input.bin")

    def execute(self, role, epoch, program, inputs):
        step = self._next("execute")
        return self._stub(step, f"{program}.bin"), step["report"]

    def partial(self, holder, index, epoch, object_path):
        return self._stub(self._next("partial"), f"{holder}.part")

    def fuse(self, role, epoch, partials, length, count):
        return self._next("fuse")["values"]

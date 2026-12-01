# The example backend

A backend is everything off the ledger that acts for a role: it encrypts, evaluates, holds shares and contributes to releases. This directory holds one example of each evaluation class the specification names, a chain driver, the matching case end to end, and conformance cases that run without a ledger.

Nothing here is part of the specification. A deployment brings its own backend and states what it provides in a profile, a key context descriptor and a conformance statement.

## The three backends

| Name | Evaluation class | What it does |
| --- | --- | --- |
| `openfhe` | `fheif.evaluation.homomorphic` | Threshold BFV over bits with OpenFHE 1.6.1. The holders of an epoch generate the key jointly; each keeps an additive share and all of them are needed to decrypt. Programs are circuits of `xor`, `and`, `not` and a packing step, evaluated on ciphertexts |
| `test-only` | `fheif.evaluation.test-only` | The same commands on plain bits. Every file it writes carries the banner `FHEIF-TEST-ONLY-NOT-CONFIDENTIAL`. It protects nothing and is registered under a profile that says so |
| `recorded` | that of the recorded run | Replays the steps of an earlier run of a live backend, in order, without computing anything. An object is a stub that carries the commitment of the object of the recorded run. It lets the ledger part of the matching case run on a host that has no encryption library |

Parameters of the `openfhe` backend, as declared in [the profile](../assets/erc-8525/examples/matching/profile.json): plaintext modulus 2, one ciphertext per bit, multiplicative depth 12, ring dimension 16384 at the 128-bit classical level of the library, noise flooding for partial decryptions. One encrypted bit is about 1.8 MB, a 16-bit input about 29 MB, the joint evaluation key about 13 MB and a share about 0.9 MB. The ledger sees the 32-byte commitment of an object and nothing else.

## One role, one process

Every step of a role runs as an operating-system process of its own (`fheif/worker.py`), started by `fheif/roles.py` with a directory that holds only what the role may read:

| Command | Reads | Used by |
| --- | --- | --- |
| `context` | nothing | a coordinator that holds no share |
| `keygen` | the public material; writes the holder's own share | each holder, in turn |
| `evalprod`, `partial` | the public material and the holder's own share | each holder |
| `evalsum`, `evalmult` | the public material | the coordinator; they combine what the holders published |
| `encrypt` | the context and the joint public key | a submitter |
| `execute` | the context and the joint evaluation key | an executor, and an account that re-executes |
| `fuse` | the context and the contributions it was given | an audience |

A holder attests first and contributes only once the disclosure is `RELEASED`, that is, after the attestation that completes the quorum. Its contribution is sealed to the delivery key of the audience (`fheif/delivery.py`, NaCl sealed boxes); the hash of that key is part of the disclosure request.

Re-execution compares object bytes: evaluation is deterministic for a fixed library version, context, evaluation key, inputs and program, which is the equivalence rule the profile declares.

All processes run on one machine under one user. The separation is by process and directory, not by host or network.

## Files

| File | Content |
| --- | --- |
| `fheif/bfv.py` | The OpenFHE context, serialization, gates over ciphertexts |
| `fheif/programs.py` | The programs of the matching case over an abstract gate set: lower of two quotes, cap check, four views |
| `fheif/worker.py` | The commands of the `openfhe` backend |
| `fheif/testonly.py` | The commands of the `test-only` backend |
| `fheif/roles.py` | Starts role processes with their directories, keeps the log of who ran what; the `recorded` backend |
| `fheif/store.py` | Objects by commitment |
| `fheif/delivery.py` | Delivery keys and sealed contributions |
| `fheif/chain.py` | Accounts, transactions, expected refusals, typed data |
| `fheif/common.py` | Canonical documents, identifiers, class names |
| `loop.py` | The matching case end to end against a deployed registry, ledger and authorizer |
| `conformance.py` | Conformance cases of a backend, without a ledger |
| `pack.py` | Packs a record into short text parts for copying out of a terminal |

## Running

```sh
PYTHON=python3.12 bash scripts/setup.sh live        # once; the OpenFHE wheel is for CPython 3.12 on x86-64 Linux
bash scripts/evidence-run.sh live                   # the matching case, live, on a local node
bash scripts/evidence-run.sh replay                 # the same transactions, replayed; needs web3 only
.venv/bin/python backend/conformance.py --backend openfhe --bits 8 --report deployments/anvil/backend-conformance.json
.venv/bin/python backend/conformance.py --backend test-only --bits 8
```

The live run takes about two minutes and writes about 1.2 GB of ciphertexts and keys under `work/`, which is not kept. It writes three things under `deployments/anvil/`: `evidence.json` (checks, identifiers, transactions), `artifacts.json` (the steps of the backend, which the `recorded` backend replays) and `documents/` (the key material and access documents of the two epochs and the second policy version).

## Conformance cases

`conformance.py` checks what a ledger cannot:

- the three rounds give the plain result on six sets of inputs, a tie and the ends of the range among them;
- a view output is one ciphertext that holds its layout and zero beyond it;
- re-execution in another process gives identical bytes;
- fewer contributions than all holders give no plaintext;
- the key material of a second epoch differs from the first, shares of the first do not open an object of the second, and shares of the second do;
- objects of two epochs are not computed on together;
- a value outside the declared range, an unknown program, a wrong number of inputs and an object of another profile are refused;
- the process of the executor was given no share, and the process of each holder its own shares only.

With the `openfhe` backend at 8 bits: 22 of 22.

## Limits

- No proof that an input is well formed. A submitter declares it and the evidence item says "self-declared".
- No proof that a partial decryption is correct. The evidence item names the mechanism `fheif.mechanism.none`.
- No conversion of objects between key epochs. The ledger rule for `CONVERT` is implemented and tested; this backend performs none.
- No bootstrapping. A program deeper than the declared depth is outside the profile.
- The probability of an incorrect decryption is not quantified by the profile. Parameters are those the library generates for the stated depth.

# FHE Interaction Framework (FHE-IF)

Scopes, key contexts, disclosure views and records for interactions computed on fully homomorphically encrypted objects.

FHE-IF is a framework for interactions in which several parties submit, pass on, compute on and update protected objects that nobody decrypts on the way, and in which information is released to named audiences on valid authority, under declared trust conditions and with recorded evidence. Subjects are accounts of any kind; autonomous agents are the main intended users.

FHE-IF fixes how the objects of such an interaction are identified, bound to each other, authorized, recorded and refused. It does not fix an encryption scheme, parameters, a key generation protocol, a proof system or a place where ciphertexts are kept: those are declared by a profile and a key context, and the same rules apply whatever they declare.

| | |
| --- | --- |
| Status | Draft, version 0.2.0 |
| Specification | [ERCS/erc-8525.md](ERCS/erc-8525.md), ERC-8525 |
| Pull request | [ethereum/ERCs#2239](https://github.com/ethereum/ERCs/pull/2239) |
| Discussion | [Ethereum Magicians, topic 30542](https://ethereum-magicians.org/t/erc-8525-fhe-interaction-framework-fhe-if/30542) |
| Sepolia | `FHEIFRegistry` 0xD88620Cba11BEf4DBA65C3fa7Cb81E7753AC8B8b, `FHEIFLedger` 0x3b625A50134b77bF9C22FF09e7089659fDC06841, `FHEIFGrantAuthorizer` 0x3b626279BEf96Ad34F2E0Ad1b85192679fe8f6C7; see [docs/sepolia-evidence.md](docs/sepolia-evidence.md) |
| Requires | ERC-165, EIP-712, ERC-1271 |
| Author | Gary Yang ([@garyyang-finchip](https://github.com/garyyang-finchip)) |
| License | CC0-1.0 |

## What it defines

- **Eight kinds of object.** Activity scope, crypto profile, key context with its key epochs, protected object, policy version with its authorizer, operation, disclosure under a disclosure view, and item of evidence. An organisation or a group is not one of them: a scope, a key context and an organisation are three separate boundaries, and one key context can serve several scopes.
- **Two independent flows.** An operation is requested, admitted, executed on ciphertexts by a party that needs no decryption capability, and accepted; its outputs are objects that later operations use while they stay encrypted. A disclosure of one object under one view to one audience is requested, authorized, and released by the holders of decryption capability, each of whom asks the ledger again, at the moment it commits to contribute, whether the release still stands.
- **Views instead of levels.** What an audience may learn is a disclosure view: which objects, which program, which complete output. A release is a whole view output and nothing else. "Public" is an audience, and no view includes another.
- **Capabilities that are asked, not listed.** Eight named capabilities (submit an input, request an operation, execute one, accept a result, request a disclosure, receive a view, approve a disclosure, anchor a record) are answered by the authorizer of a policy version. The ledger holds no table of members.
- **Policy versions.** A later version narrows authority over earlier objects unless the first version reserved the right to govern. Requests in flight end with the version they were admitted under.
- **Key epochs.** Each epoch has its own material, access structure and holders, a status (active, retired, revoked) and a declared way of carrying earlier objects over (retain, convert, reset). A holder of a later epoch holds nothing of an earlier one.
- **Evidence per proposition.** Who supports which proposition (an input is well formed, an operation is correct, a decryption is correct, a disclosure is authorized) by which mechanism. There is no "verified" flag and no ranking of mechanisms.
- **Records.** Open fields on the ledger, or salted commitments and batch roots that are opened to whoever is entitled.
- **Signed requests.** Operation and disclosure requests are EIP-712 typed data; the digest is the identifier, a request is admitted once, and contract accounts sign through ERC-1271.
- **A conformance statement** in four parts that are not levels of one another: base, enforcement, evidence, records.

Out of scope: encryption schemes and parameters, key generation and resharing protocols, proof systems, the encoding of ciphertexts, transport between parties, and where ciphertexts are kept.

## Repository layout

| Path | Content |
| --- | --- |
| `ERCS/erc-8525.md` | The specification |
| `assets/erc-8525/contracts/interfaces/` | Types and the interfaces `IFHEIFRegistry`, `IFHEIFLedger`, `IFHEIFAuthorizer` |
| `assets/erc-8525/contracts/` | Reference implementation: `FHEIFRegistry`, `FHEIFLedger` |
| `assets/erc-8525/contracts/modules/` | An example authorizer: `FHEIFGrantAuthorizer` |
| `assets/erc-8525/schemas/` | JSON Schemas of the documents |
| `assets/erc-8525/examples/matching/` | Documents of the matching case |
| `assets/erc-8525/vectors/` | Constants, type hashes, interface identifiers, worked identifiers, document hashes |
| `test/` | Foundry tests, including the vectors |
| `backend/` | The example backend (threshold BFV over bits, a test-only stand-in, a recorded replay), the chain driver, the matching case end to end, backend conformance cases |
| `tools/` | Vector generation, written from the specification without the Solidity code |
| `scripts/` | Library setup, evidence runs, filing package builder |
| `deployments/` | Records of evidence runs |
| `docs/` | Decision log, records of the local and Sepolia runs, filing and Sepolia runbooks, text of the discussion topic |

## What the reference implementation covers

| Part of the specification | Implemented |
| --- | --- |
| Registry: profiles, key contexts and epochs, scopes and policy versions, views | yes |
| Ledger: objects, operations, disclosures with approvals and attestations, evidence, anchors, signed requests | yes |
| Example authorizer: grants that can be signed, passed on in narrower form, revoked and frozen | yes |
| Backend, homomorphic class: threshold BFV over bits, joint key generation, one process per role | yes, as an example |
| Backend, test-only class: the same flow on plain bits, labelled as protecting nothing | yes |
| Carry-over `RETAIN` and `RESET` between key epochs | yes |
| Carry-over `CONVERT` | ledger rule implemented and tested; no backend performs a conversion |
| Proofs of well-formed inputs, proofs of correct partial decryption | no; the conformance statement of the example says so |
| Roles separated by host or network | no; the example runs every role as a process of its own on one machine |

`FHEIFRegistry` and `FHEIFLedger` have no owner, no upgrade path and no privileged account. A key context and a scope are controlled by the account that created them. Runtime sizes: registry 8,883 bytes, ledger 22,338 bytes, example authorizer 6,463 bytes.

## Build and test

Requires [Foundry](https://github.com/foundry-rs/foundry) (tested with 1.7.1) and Python 3.9 or later.

```sh
bash scripts/setup.sh                              # forge-std into lib/, a Python environment into .venv/
forge test                                         # 133 tests in 8 suites
.venv/bin/python tools/vectors.py --check          # the vectors are what the definitions give
.venv/bin/python scripts/make-filing-package.py --check   # the specification against the files it quotes
bash scripts/evidence-run.sh replay                # the matching case on a local node, replayed
```

`tools/vectors.py` computes every identifier, type hash and document hash from the definitions of the specification and uses none of the Solidity code; `test/FHEIFVectors.t.sol` replays the result against the contracts, so the derivations are implemented twice.

`scripts/make-filing-package.py --check` verifies that the specification quotes the interfaces exactly, that every value it quotes is in the vectors, that every example document is valid under its schema, and that every asset is linked. Without `--check` it also writes `ercs-pr-package/`, the files that go to the ERCs repository; that directory is generated and not kept here.

The live backend needs the OpenFHE Python wheel, which exists for CPython 3.12 on x86-64 Linux:

```sh
PYTHON=python3.12 bash scripts/setup.sh live
bash scripts/evidence-run.sh live                  # about two minutes, about 1.2 GB of ciphertexts in work/
.venv/bin/python backend/conformance.py --backend openfhe --bits 8
```

See [backend/README.md](backend/README.md).

## The matching case

Two suppliers each submit a quote and a client submits a cap, all encrypted as 16 bits under a key that the three of them generated jointly; each holds one share and all three are needed to decrypt. An executor that holds no share computes three rounds on the ciphertexts: which quote is lower, whether it is within the cap, and four views of the result (for the client, for each supplier, for everybody). Nothing is decrypted between the rounds. A second account re-executes every round and the client accepts on that evidence. Each view is then released to its audience by the three holders and to nobody else.

The case goes on through the refusals and changes the specification describes: a request for somebody else's view, a replayed request, a view asked for under another view, a wrong policy version, key context or key epoch, a second scope reaching for the objects of the first, a foreign signature; a release that needs two approvals and is stopped by a revocation between two attestations; expiry; a paused scope; a new policy version that strands what was in flight; and a supplier that leaves, after which a new key epoch is generated without it.

It is run end to end by `backend/loop.py`. The record of the local run is [deployments/anvil/evidence.json](deployments/anvil/evidence.json), described in [docs/local-evidence.md](docs/local-evidence.md): 81 checks, 146 transactions, 84 role processes, under the release rule of revision 0.2.0, in which holders contribute only once the disclosure is `RELEASED`. The same case was replayed on Sepolia on 2026-11-29 from the run made under revision 0.1.x: 77 checks, 146 transactions; see [docs/sepolia-evidence.md](docs/sepolia-evidence.md). A replay of the new run on Sepolia is to follow.

## Gas

Measured on a local node with the gas rules in force before state creation was repriced (EIP-8037, which Sepolia has used since October 2026). On Sepolia the three deployments used 7.09 times and the other transactions 3.24 times the gas below, 157,915,978 for the whole case; see [docs/sepolia-evidence.md](docs/sepolia-evidence.md). The evidence run takes its limits from the node.

| Operation | Gas |
| --- | --- |
| Deploy `FHEIFRegistry` | 1,973,550 |
| Deploy `FHEIFLedger` | 4,883,499 |
| Deploy `FHEIFGrantAuthorizer` | 1,452,135 |
| Register a profile | 93,414 |
| Create a key context with its first epoch | 263,279 |
| Open a further key epoch | 181,509 |
| Create a scope with its first policy version | 165,839 |
| Activate a policy version | 78,642 |
| Define a view | 190,511 to 190,523 |
| Grant a capability (example authorizer) | 214,813 to 255,381 |
| Submit an input | 240,211 to 240,223 |
| Request an operation | 431,795 to 438,717 |
| Request an operation through a relayer, signed | 440,003 |
| Submit a result | 318,881 to 338,793 |
| Record an item of evidence | 143,020 to 165,534 |
| Accept a result | 112,355 to 112,367 |
| Request a disclosure | 352,407 to 394,608 |
| Approve a disclosure | 178,508 to 186,712 |
| Attest a release (one holder) | 164,323 to 193,792 |
| Anchor a committed record | 130,286 |
| The matching case, 146 transactions | 38,829,220 |

## Deployments

Sepolia, chain id 11155111, deployed on 2026-11-29 by `0xd117239736c622C966AF3a99aA5643C7d100155F`:

| Contract | Address |
| --- | --- |
| `FHEIFRegistry` | [0xD88620Cba11BEf4DBA65C3fa7Cb81E7753AC8B8b](https://eth-sepolia.blockscout.com/address/0xD88620Cba11BEf4DBA65C3fa7Cb81E7753AC8B8b) |
| `FHEIFLedger` | [0x3b625A50134b77bF9C22FF09e7089659fDC06841](https://eth-sepolia.blockscout.com/address/0x3b625A50134b77bF9C22FF09e7089659fDC06841) |
| `FHEIFGrantAuthorizer` | [0x3b626279BEf96Ad34F2E0Ad1b85192679fe8f6C7](https://eth-sepolia.blockscout.com/address/0x3b626279BEf96Ad34F2E0Ad1b85192679fe8f6C7) |

The matching case was run against them as a replay of the recorded steps of the local run of revision 0.1.x: 77 of 77 checks, 146 transactions in blocks 12235135 to 12235300. Nothing was computed during that run. Revision 0.2.0 changes no contract and no transaction, only when holders contribute off the ledger; a replay of its recorded run on Sepolia is to follow. Record in [deployments/sepolia/evidence.json](deployments/sepolia/evidence.json), account in [docs/sepolia-evidence.md](docs/sepolia-evidence.md), method in [docs/sepolia-runbook.md](docs/sepolia-runbook.md).

## Documents

- [docs/decision-log.md](docs/decision-log.md): the design decisions behind the specification
- [docs/local-evidence.md](docs/local-evidence.md): the local run of the matching case, what it shows and what it does not
- [docs/sepolia-evidence.md](docs/sepolia-evidence.md): the run on Sepolia, its addresses, phases and cost
- [docs/filing-runbook.md](docs/filing-runbook.md): how the specification is filed with the ERCs repository
- [docs/sepolia-runbook.md](docs/sepolia-runbook.md): how the on-chain evidence run is made
- [docs/magicians-post.md](docs/magicians-post.md): text of the discussion topic
- [backend/README.md](backend/README.md): the example backend
- [CHANGELOG.md](CHANGELOG.md)

## License

[CC0-1.0](LICENSE).

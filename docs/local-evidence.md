# Local run of the matching case, 2026-12-01

The matching case of the specification was run end to end on a local node, against freshly deployed reference contracts, with the threshold BFV backend of this repository (`bash scripts/evidence-run.sh live`). The record is [deployments/anvil/evidence.json](../deployments/anvil/evidence.json). The steps of the backend are recorded in [deployments/anvil/artifacts.json](../deployments/anvil/artifacts.json), from which the same transactions can be replayed without an encryption library.

This run replaces the run of 2026-11-28 (`20261128-local`). Revision 0.2.0 changed when a holder contributes: only once the disclosure is `RELEASED`, after the attestation that completes the quorum, and no longer right after its own attestation. The 146 transactions are the same, with the same labels in the same order; what changed is the order of the steps off the ledger, and the checks of the audit and expiry cases.

| | |
| --- | --- |
| Run | `20261201-local` |
| Chain | Local node (anvil of Foundry 1.7.1), chain id 31337 |
| Contracts | This repository at version 0.2.0, solc 0.8.28, optimizer 200 runs, `via_ir`, EVM version cancun, no metadata hash |
| Backend | OpenFHE 1.6.1, threshold BFV over bits, 16-bit values, CPython 3.12 |
| Checks | 81, all passed |
| Transactions | 146, all successful; 38,829,220 gas |
| Role processes | 84 |
| Duration | 76 seconds |

A check is a comparison the driver makes with what the specification gives. A refusal is checked by calling the ledger without sending and reading the error it names; a run in which a step gives another result ends as failed.

## What was run

| Phase | Checks | What happened |
| --- | --- | --- |
| Declarations | 1 to 10 | Registry, ledger and example authorizer deployed. A homomorphic profile registered. Three holders (two suppliers and the client) generate the key of epoch 1 jointly, each in a process of its own; the controller of the key context and the executor hold no share. A scope with its first policy version, five views and the grants of the roles |
| Three rounds | 11 to 22 | Two quotes and a cap submitted as encrypted 16-bit values. `best-quote`, `cap-check` and four view programs executed by an account that holds no share, one of them on a request signed by the client and sent by a relayer. Each result re-executed by a second account, byte for byte, recorded as evidence and then accepted by the client. No disclosure was requested between the rounds |
| Releases | 23 to 29 | Each view released to its audience by the three holders: all three attest, the disclosure becomes `RELEASED` at the third attestation, and only then do they contribute. The client learns a deal with the second supplier at 39800, the first supplier 0, the second supplier 1, everybody 1. Two contributions of three give nothing |
| Refusals | 30 to 40 | Somebody else's view, a replayed request, a view object under another view, the state under a view, a policy version not in force, another key epoch, another key context, a second scope asking for and computing on an object of the first, a foreign signature, the executor asking for a view |
| Authority at release | 41 to 56 | The audit view needs two approvals. A holder cannot attest before them. The first holder attests and contributes nothing, since the release is incomplete; the grant of the auditor is then revoked: the next holder is refused and does not attest, the disclosure ends `REFUSED`, and no holder ever contributed, so the auditor holds nothing. A second request is released. A request left to expire after one attestation is refused and marked `EXPIRED`, and the holder that attested contributed nothing to it. While the scope is paused nothing is attested or submitted, the request cannot be closed, and after the resume it is released |
| Policy update | 57 to 61 | Version 2 is activated with an operation and a release in flight under version 1: the operation takes no result and ends `EXPIRED`, the release cannot proceed and ends `REFUSED` |
| Change of key epoch | 62 to 79 | The second supplier leaves. Epoch 2 is opened with `RETAIN` and key material that the remaining holders and a new supplier generate. Epoch 1 accepts nothing new; its shares do not open an object of epoch 2; an object of epoch 1 is still released by the holders of epoch 1; a round under epoch 2 ends in no deal and the client view shows nothing else; objects of two epochs are not computed on together; after epoch 1 is revoked none of its objects is released |
| Committed record | 80 to 81 | A record anchored as a salted commitment opens with its salt and with no other; an account without the capability anchors nothing |

## Role processes

Every step of a role off the ledger ran as an operating-system process of its own, with a directory that held the public material and, for a holder, that holder's own shares. The 84 processes ran for nine roles: the coordinator of a key ceremony (public material only), the three holders of epoch 1 and the new holder of epoch 2, the executor, the account that re-executes, the auditor, and a member of the public who puts the contributions to the public view together.

## What the run shows

- The ledger admitted, refused, authorized and released exactly as the specification states.
- Every computation ran on ciphertexts, in a process that had the public evaluation key and no share.
- No party ever held the whole key: shares were generated and used one holder per process.
- A release needed a contribution of every holder of the epoch of the object.
- No holder contributed before the attestation that completed the quorum. A revocation or an expiry between two attestations left the audience with nothing.

## What the run does not show

- Separation of roles by host or network. All processes ran on one machine under one user.
- That an input was well formed. Submitters declared it and nothing proved it.
- That a partial decryption was computed correctly. No proof exists in this profile.
- That no decryption happened outside the recorded path. With all holders acting together outside the ledger, nothing on the ledger would show it.
- Conversion of objects between key epochs. The ledger rule is tested; no backend performed one.
- Anything about the cost or the behaviour of the contracts on a public network. The gas figures are those of a local node; the run on Sepolia is described in [sepolia-evidence.md](sepolia-evidence.md).

## Replays

The recorded steps were replayed against freshly deployed contracts (`bash scripts/evidence-run.sh replay`), with CPython 3.9 and web3 7.16 and no encryption library: 80 of 80 checks, 146 transactions. The check that is not made in a replay is "the processes that computed were given no share", because a replay starts no such process.

A replay computes nothing. It shows that the ledger does the same with the same requests; what it says about cryptography is what the recorded run says.

The same replay was rehearsed as a run on a public network (`bash scripts/evidence-run.sh rehearsal`): a node with a block every second, accounts funded by budget, real waiting for the two periods that have to pass, balances returned at the end. 80 of 80 checks, 146 transactions and 18 transfers between the deployer and the role accounts, in 787 seconds.

## Backend conformance

`backend/conformance.py --backend openfhe --bits 8`: 22 of 22 cases; record in [deployments/anvil/backend-conformance.json](../deployments/anvil/backend-conformance.json). The same cases pass with the test-only backend, where they show nothing about confidentiality.

## Tests of the contracts

`forge test`: 133 tests in 8 suites, among them a fuzz test of record openings and the replay of the vectors that `tools/vectors.py` computes without the Solidity code.

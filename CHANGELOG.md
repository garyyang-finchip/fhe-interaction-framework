# Changelog

## 0.2.1 (2026-12-01)

Sepolia evidence for revision 0.2.0. No change to the specification, the contracts, the vectors or the driver.

- The local run `20261201-local` was replayed on Sepolia against freshly deployed contracts: 80 of 80 checks, 146 transactions in blocks 12249515 to 12249684, 157,916,134 gas. `FHEIFRegistry` 0x41b126463FAc97eB2B612950482c13d232Ac4cdA, `FHEIFLedger` 0x6495168C35C874121Db12311F91e2DC2596Ed38b, `FHEIFGrantAuthorizer` 0xc0db30b7dD6287ecBFBdAf3d7B7Dac3227ea0C2E. The checks of the release rule hold on Sepolia: no holder contributes before `RELEASED`, and the auditor holds nothing after the revocation.
- `deployments/sepolia/evidence.json` and the key material documents of the run are replaced; the key access documents and the second policy version are unchanged. `docs/sepolia-evidence.md` describes the new run and keeps the run of 2026-11-29, whose contracts are superseded, and the first attempt.
- README and the text of the discussion topic refer to the new deployment.

## 0.2.0 (2026-12-01)

Release rule, after review on the discussion topic. No contract, interface or transaction changes; the deployed bytecode is identical.

- A holder contributes only once the disclosure is `RELEASED`, that is, after the attestation that completes the release quorum is included, and never to a disclosure that is `REFUSED` or `EXPIRED`. Until 0.1.x a holder contributed after its own attestation, so a revocation between the first and the last attestation stopped the record while a contribution was already with the audience. The specification changes in the holder rules of the release, the table of disclosure states, the rationale, the audit test case and the finality consideration.
- Security Considerations: a new paragraph on departed holders, who keep their shares of the epochs they held.
- `IFHEIFLedger`: the note on `attestRelease` says that holders contribute only after the quorum. Comment only; the interface identifier and the bytecode are unchanged.
- One test more: the release event is emitted by the attestation that completes the quorum and by no other (133 tests).
- The reference backend attests for every holder, then contributes once the disclosure is `RELEASED`. The audit case now ends with no contribution delivered, and the holder that attested to a request that expired contributed nothing.
- New local run `20261201-local` with the threshold BFV backend: 81 checks, 146 transactions, 84 role processes. The example key material of epoch 1 and its vector follow the new run.

## 0.1.5 (2026-11-29)

Sepolia evidence. No change to the specification, the contracts, the vectors or the driver.

- The matching case was replayed on Sepolia against freshly deployed contracts with revision 0.1.4 of the driver: 77 of 77 checks, 146 transactions in blocks 12235135 to 12235300, 157,915,978 gas. `FHEIFRegistry` 0xD88620Cba11BEf4DBA65C3fa7Cb81E7753AC8B8b, `FHEIFLedger` 0x3b625A50134b77bF9C22FF09e7089659fDC06841, `FHEIFGrantAuthorizer` 0x3b626279BEf96Ad34F2E0Ad1b85192679fe8f6C7.
- The record is `deployments/sepolia/evidence.json`, the documents of the run are in `deployments/sepolia/documents/`, and `docs/sepolia-evidence.md` gives the addresses, phases, cost and the first attempt that stopped.
- README, local evidence, Sepolia runbook and the text of the discussion topic refer to the deployment.

## 0.1.4 (2026-11-29)

Chain driver, for the run on a public network. No change to the specification, the contracts, the vectors or the recorded run.

- On a public network every read (view calls, gas estimates, refusal checks, balances, logs) is made at the block of the last transaction the driver saw included, and not at "latest". A node behind that block answers with an error and the read is asked again, up to 30 times. A first run on Sepolia stopped when such a node answered a read with `UnknownSubject`: it did not yet know a subject that the run had just created.

## 0.1.3 (2026-11-29)

Number 8525 assigned by an editor in the pull request. No change to the text of the specification beyond its number and links, and none to the contracts, the vectors or the recorded run.

- `ERCS/erc-9999.md` is now `ERCS/erc-8525.md` and `assets/erc-9999/` is now `assets/erc-8525/`, with `eip: 8525` in the preamble and every asset link of the specification on `../assets/eip-8525/`.
- The discussion topic is renamed `ERC-8525: FHE Interaction Framework (FHE-IF)`; the `discussions-to` line carries its new address.
- Every path in the tests, the backend, the tools, the scripts and the documents follows the new directory.

## 0.1.2 (2026-11-29)

Chain driver, for the run on a public network. No change to the specification, the contracts or the recorded run.

- After every transaction on a public network the driver pauses briefly before the next read, asks for a gas estimate again if the first one fails, and asks a few times before it takes another answer to a refusal check than the expected one as final. An endpoint that answers from a node behind the latest block no longer fails a check.
- The text of the discussion topic is recorded as posted: the pull request link is on one line.

## 0.1.1 (2026-11-29)

Filed.

- Discussion topic opened on Ethereum Magicians as topic 30542. Its link is on the `discussions-to` line of the specification, which is the only change to the specification.
- Pull request ethereum/ERCs#2239, `Add ERC: FHE Interaction Framework`, from the branch `add-erc-fhe-interaction` of the fork.
- README, filing runbook and the text of the discussion topic carry both links.

## 0.1.0 (2026-11-28)

First version.

- Specification `ERCS/erc-9999.md`, FHE Interaction Framework (FHE-IF), with the placeholder number 9999. Requires ERC-165, EIP-712 and ERC-1271.
- Interfaces `IFHEIFRegistry`, `IFHEIFLedger`, `IFHEIFAuthorizer` and the types in `FHEIFTypes.sol`. Interface identifiers `0x2b46110f`, `0x037b2205`, `0xb293c9c5`.
- Reference implementation `FHEIFRegistry` and `FHEIFLedger`, with no owner, no upgrade path and no privileged account, and the example authorizer `FHEIFGrantAuthorizer`.
- 132 Foundry tests in 8 suites.
- Nine JSON Schemas, the documents of the matching case, and vectors computed by `tools/vectors.py` without the Solidity code and replayed against the contracts.
- Example backend: threshold BFV over bits with OpenFHE 1.6.1, one process per role; a test-only stand-in on plain bits; a recorded backend that replays the steps of a live run. Backend conformance cases, 22 of 22 with the live backend at 8 bits.
- The matching case end to end on a local node: 78 checks, 146 transactions, 38,829,148 gas, 87 role processes. Record in `deployments/anvil/`, account in `docs/local-evidence.md`. Replayed without an encryption library under CPython 3.9, and rehearsed as a run on a public network.
- `scripts/make-filing-package.py` checks the specification against the files it quotes and writes the 39 files that go to the ERCs repository. The specification passes the ERCs validator, the Markdown linter and the spell checker with the configuration of the ERCs repository.
- Decision log, filing runbook, Sepolia runbook, text of the discussion topic.

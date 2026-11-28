# Changelog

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

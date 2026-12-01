# Sepolia evidence run of 2026-11-29

This run replays the local run of revision 0.1.x, in which a holder contributed right after its own attestation. Revision 0.2.0 has holders contribute only once the disclosure is `RELEASED`. The contracts and the 146 transactions are the same under both; the checks of the audit and expiry cases differ. A replay of the run of revision 0.2.0 is to follow and will replace this account.

The reference implementation was deployed on Sepolia and the matching case of the specification was run against it end to end (`bash scripts/evidence-run.sh sepolia`, revision 0.1.4). The record is [deployments/sepolia/evidence.json](../deployments/sepolia/evidence.json).

The run is a replay. The local run of 2026-11-28 ([local-evidence.md](local-evidence.md)) computed on ciphertexts with the threshold BFV backend and recorded every step of that backend. This run sent the same requests, results, approvals, attestations and records against freshly deployed contracts, with the commitments of the recorded objects. Nothing was encrypted, evaluated or decrypted during it. It shows what the ledger does on a public network; what it says about cryptography is what the recorded run says.

| | |
| --- | --- |
| Run | `20261129-sepolia`, replaying `20261128-local` |
| Chain | Sepolia, chain id 11155111 |
| Blocks | 12235128 to 12235309 (2026-11-29, 06:34:24 to 07:14:00 UTC); the 146 transactions of the case are in blocks 12235135 to 12235300 |
| Checks | 77, all passed |
| Transactions | 146, all successful, and 18 transfers between the deployer and the role accounts |
| Gas | 157,915,978 for the 146 transactions |
| Fees | 0.031583 ETH for the 146 transactions, 0.000076 ETH for the transfers |
| Source | This repository at revision 0.1.4, solc 0.8.28, optimizer 200 runs, `via_ir`, EVM version cancun, no metadata hash |
| Documents | Anchored by hash; in [deployments/sepolia/documents](../deployments/sepolia/documents) |

A check is a comparison the driver makes with what the specification gives. A refusal is checked by calling the ledger without sending and reading the error it names. The 77 checks are the checks of the local run except "the processes that computed were given no share", which a replay cannot make because it starts no such process. Their names and details are identical to those of a replay on a local node, and the 146 transactions have the same labels, in the same order, as those of the local run.

## Contracts

| Contract | Address | Deployed in |
| --- | --- | --- |
| `FHEIFRegistry` | [0xD88620Cba11BEf4DBA65C3fa7Cb81E7753AC8B8b](https://eth-sepolia.blockscout.com/address/0xD88620Cba11BEf4DBA65C3fa7Cb81E7753AC8B8b) | block 12235135 |
| `FHEIFLedger` | [0x3b625A50134b77bF9C22FF09e7089659fDC06841](https://eth-sepolia.blockscout.com/address/0x3b625A50134b77bF9C22FF09e7089659fDC06841) | block 12235136 |
| `FHEIFGrantAuthorizer` | [0x3b626279BEf96Ad34F2E0Ad1b85192679fe8f6C7](https://eth-sepolia.blockscout.com/address/0x3b626279BEf96Ad34F2E0Ad1b85192679fe8f6C7) | block 12235137 |

## Identifiers

| | |
| --- | --- |
| Profile | `0xbd21b30e43074b9d7df03ec5eadb24075ca1c4377b522cebdabfcb49d24e2bd8` |
| Key context | `0x37929ae5878954f1c97013f80dea68a5cb971c63c1e5527637c9a6296aa8c2b0` |
| Scope | `0x2a893da867ab7d9c0b82d09e730b9e9162b9a9f7fc4dcc378781f71dbc41a8c4` |

The profile identifier and the program hashes are those of the local run: they depend only on documents. Key context, scope, views, objects, operations and disclosures carry the chain, the contracts and the accounts in their derivation, so they differ from the local run; the record lists all of them. The key access documents name the holders of each epoch by address and therefore differ from those of the local run; the key material documents and the second policy version are the same.

## Accounts

Every account was derived from the deployer key for this run.

| Role | Address | Transactions | Gas |
| --- | --- | --- | --- |
| deployer, controller of the scope | `0xd117239736c622C966AF3a99aA5643C7d100155F` | 44 | 87,445,713 |
| client, holder in both epochs | `0x73a06873Fe04Df9b320Daae4B67B3F98758c4787` | 39 | 29,442,140 |
| supplier-a, holder in both epochs | `0x35C5862cef0DeD963f0AbA4B5c463Ec6c7891dA5` | 16 | 8,000,531 |
| supplier-b, holder in epoch 1 | `0x6DB0813fDA440A4F91CB6DE09a566b8Db90f908D` | 10 | 4,542,108 |
| relayer, who sends what others signed, closes what has ended and controls the second scope | `0x102436552a2568567c0F1dF17aCb7A241FB0Ec2f` | 10 | 5,303,039 |
| executor | `0x41Ef40a3F67C74322826f1Ec9cC32f28D7f126d9` | 9 | 10,551,845 |
| verifier, who re-executes | `0x596fd166FFdad675F8a1CFD466313B60870AE4d2` | 9 | 6,186,174 |
| auditor | `0xa2424d9Fe011Da9cE9E568468334Bc3B3557b21E` | 3 | 2,863,219 |
| key-admin, controller of the key context | `0x5b414d0E10c2084276a52748bbDe8B695D285Fd0` | 3 | 1,887,662 |
| supplier-d, holder in epoch 2 | `0xFf8027340566843B54841C93A98FFFFCE94Bb9Fb` | 3 | 1,693,547 |

## Phases

| Phase | Blocks | What happened |
| --- | --- | --- |
| Funding | 12235128 to 12235134 | Seven role accounts topped up from the deployer; two more top-ups later in the run |
| Declarations | 12235135 to 12235166 | Three contracts deployed; profile, key context with epoch 1, scope with policy version 1, five views, the grants of the roles, two approvals required for the audit view |
| Three rounds | 12235167 to 12235196 | Two quotes and a cap submitted and declared well formed; `best-quote` on a request signed by the client and sent by the relayer; `cap-check` and four view programs; every result re-executed, recorded as evidence and accepted |
| Releases | 12235197 to 12235213 | Each view released to its audience by the three holders; a statement that no proof of correct decryption exists |
| Refusals | 12235214 to 12235218 | A second scope created by another account, which grants itself every capability; eleven refusals checked without sending |
| Authority at release | 12235219 to 12235258 | Two approvals; the auditor's grant revoked between two attestations, the release stopped and closed; a second request released; a request left to expire (19 blocks, 245 seconds) and marked expired; pause and resume |
| Policy update | 12235259 to 12235263 | Version 2 activated with an operation and a release in flight; both ended |
| Change of key epoch | 12235264 to 12235299 | Grants of supplier B revoked; epoch 2 opened with earlier objects retained; an epoch 1 view released by the holders of epoch 1; a round under epoch 2 with supplier D; epoch 1 revoked |
| Committed record | 12235300 | A salted commitment anchored and opened |
| Return | 12235301 to 12235309 | Nine role accounts returned what they had left to the deployer |

## Cost

The base fee stayed between 10 and 13 wei and the driver paid a tip of 0.2 gwei, so every transaction cost about 0.2 gwei per gas.

| | Local node | Sepolia | Ratio |
| --- | --- | --- | --- |
| Three deployments | 8,309,184 | 58,899,778 | 7.09 |
| The other 143 transactions | 30,519,964 | 99,016,200 | 3.24 |
| All 146 transactions | 38,829,148 | 157,915,978 | 4.07 |

Sepolia prices state creation at 1,530 gas per byte (EIP-8037), which is where the difference comes from. The runbook had expected 125,000,000 to 145,000,000 gas from the ratios of an earlier run; the run used more, and stayed within the budget the driver checks before sending (190,870,000 gas at the fee cap).

## The first attempt

A first attempt with revision 0.1.1 of the driver began at about 03:55 UTC the same day and stopped after 22 checks, at the first release of a view. Right after a transaction, the public endpoint handed a read to a node that had not yet seen the block of that transaction; the node answered `UnknownSubject` for a subject the run had just created, and the driver stopped. The contracts and the specification were not involved. Revision 0.1.4 makes every read at the block of the last transaction the driver saw included, and asks again when a node is behind it.

The contracts of the first attempt are abandoned:

| Contract | Address |
| --- | --- |
| `FHEIFRegistry` | `0xbdB492702CA5D7B56445df0eba6bA6b8A21af526` |
| `FHEIFLedger` | `0x54e40fCa909127762Aa499d3D6f8f183B8eD3e55` |
| `FHEIFGrantAuthorizer` | `0x9Ab9C30B680323E4a7320dd133529A926108Beb6` |

The role accounts of the first attempt are the same accounts; what they still held was used by the second run, which therefore funded seven of them and not nine.

## What the run shows

- The ledger, on a public network and under its gas rules, admitted, refused, authorized and released exactly as the specification states, at public addresses that anyone can read.
- The commitments on this ledger are those of the objects of the recorded run.

## What the run does not show

- Any computation, encryption or decryption: every such step was replayed from the recorded run.
- That a holder contributed after its attestation on this ledger: the contributions are those of the recorded run.
- What the recorded run itself does not show: separation of roles by host or network, proofs of well-formed inputs, proofs of correct partial decryption, and conversion between key epochs; see [local-evidence.md](local-evidence.md).

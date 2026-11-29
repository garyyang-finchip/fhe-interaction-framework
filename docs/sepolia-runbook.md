# Sepolia evidence run: how it is made

The run deploys the reference registry, ledger and example authorizer on Sepolia and sends the transactions of the matching case against them. It ends by writing `deployments/sepolia/evidence.json`.

It is a replay. The local run of 2026-11-28 ([local-evidence.md](local-evidence.md)) computed on ciphertexts with the threshold BFV backend and recorded every step of that backend in `deployments/anvil/artifacts.json`. The Sepolia run takes the objects of that run by their commitments and sends the same requests, results, approvals, attestations and records. Nothing is encrypted, evaluated or decrypted during it, so it needs no encryption library and runs on a small server.

What the Sepolia run shows is therefore what the ledger does on a public network: every admission, refusal, authorization and release with the result the specification gives, at public addresses, under the gas rules of that network. What it says about cryptography is what the recorded run says, and its record states this in its own words.

The same run was rehearsed on a local node treated as a public network: 146 transactions and 18 transfers, every check with the result the specification gives.

## What the run does

| Phase | What happens | Sent by |
| --- | --- | --- |
| Funding | Nine role accounts receive gas money from the deployer | deployer |
| Declarations | Registry, ledger and example authorizer deployed; profile, key context with epoch 1, scope with policy version 1, five views, the grants of the roles | deployer, key-admin |
| Three rounds | Three inputs; `best-quote`, `cap-check` and four view programs requested, results submitted, re-execution recorded, results accepted | suppliers, client, relayer, executor, verifier |
| Releases | Four views requested, attested by the three holders, released | client, suppliers |
| Refusals | A second scope is created by another account, which grants itself every capability. Eleven requests that the ledger refuses, each checked by a call that is not sent | relayer; the refusals are read only |
| Authority at release | Two approvals; a revocation between two attestations; a second request released; a request left to expire; pause and resume | auditor, deployer, client, suppliers, relayer |
| Policy update | Version 2 activated with an operation and a release in flight; both ended | deployer, client, relayer |
| Change of key epoch | Epoch 2 opened and epoch 1 retired; grants of the leaving supplier revoked; a round under epoch 2; epoch 1 revoked | key-admin, deployer, suppliers, client, executor, verifier |
| Committed record | A salted commitment anchored and opened | auditor |
| Return | Each role account returns what it did not spend | role accounts |

One period passes in real time: 245 seconds, for the request that is left to expire. Every other step waits for its transaction only.

Before a refusal is counted, the driver calls the ledger without sending and reads the error it names. A step that gives another result than the specification marks the run as failed. Because a public endpoint may hand a request to a node that has not yet seen the latest block, every read is made at the block of the last transaction the driver saw included, and a node behind that block is asked again; the driver also pauses briefly after every transaction.

## Accounts

Every account of the run is derived from the deployer key, so only one account is funded by hand. The deployer is the controller of the scope and deploys the contracts.

| Role | Address |
| --- | --- |
| deployer, controller of the scope | `0xd117239736c622C966AF3a99aA5643C7d100155F` |
| key-admin, controller of the key context | `0x5b414d0E10c2084276a52748bbDe8B695D285Fd0` |
| supplier-a, holder in both epochs | `0x35C5862cef0DeD963f0AbA4B5c463Ec6c7891dA5` |
| supplier-b, holder in epoch 1 | `0x6DB0813fDA440A4F91CB6DE09a566b8Db90f908D` |
| client, holder in both epochs | `0x73a06873Fe04Df9b320Daae4B67B3F98758c4787` |
| supplier-d, holder in epoch 2 | `0xFf8027340566843B54841C93A98FFFFCE94Bb9Fb` |
| executor | `0x41Ef40a3F67C74322826f1Ec9cC32f28D7f126d9` |
| verifier, who re-executes | `0x596fd166FFdad675F8a1CFD466313B60870AE4d2` |
| auditor | `0xa2424d9Fe011Da9cE9E568468334Bc3B3557b21E` |
| relayer, who sends what others signed, closes what has ended and controls the second scope of the refusals | `0x102436552a2568567c0F1dF17aCb7A241FB0Ec2f` |

The deployer key is not in this repository. It is a throwaway key for this test network only.

A run that is started again deploys fresh contracts at other addresses and uses what earlier runs left in the role accounts.

## Cost

On a local node the 146 transactions use 38,829,148 gas, of which 8,309,184 for the three deployments. Sepolia prices state creation at 1,530 gas per byte (EIP-8037); in an earlier run of another reference implementation that multiplied the cost of deployments by about six and of other transactions by two to three. By those ratios the run is expected to use between 125,000,000 and 145,000,000 gas. The driver takes every gas limit from the node, and the expected figure is replaced by the measured one after the run.

The driver sends every transaction with a fixed tip (0.2 gwei unless `TIP_WEI` says otherwise) and a fee cap of twice the base fee plus the tip. Before sending anything it checks that the deployer holds 190,870,000 gas at that cap: six times the local gas of the deployments and three times that of everything else, plus three tenths, and an allowance for the transfers to the role accounts. With a base fee near zero that is about 0.038 ETH. **0.1 Sepolia ETH on the deployer is enough while the base fee is below 0.16 gwei; 0.05 is enough while it is below 0.03 gwei.** If the deployer holds less, the driver prints the budget and sends nothing. What the role accounts do not spend comes back to the deployer at the end.

## Steps

Requires Foundry (forge, 1.7.1 or later), git and Python 3.9 or later with its `venv` module. The driver builds the contracts without the test files, which takes about 220 MB of memory and a few seconds.

```sh
git clone https://github.com/garyyang-finchip/fhe-interaction-framework.git
cd fhe-interaction-framework
forge --version
python3 --version
bash scripts/setup.sh
```

`scripts/setup.sh` fetches the test library and makes a Python environment in `.venv/` with the chain driver's packages. It installs no encryption library.

Create the environment file outside the repository. It holds two lines, the deployer key and the RPC endpoint:

```sh
printf 'export DEPLOYER_PK=%s\nexport SEPOLIA_RPC_URL=%s\n' '<deployer key>' '<Sepolia JSON-RPC endpoint>' > ~/fheif.env
chmod 600 ~/fheif.env
```

Run, in the background so that a closed terminal does not stop it:

```sh
source ~/fheif.env
nohup bash scripts/evidence-run.sh sepolia > ~/fheif-run.log 2>&1 &
tail -f ~/fheif-run.log
```

`Ctrl-C` ends the `tail` and not the run. The run takes about fifty minutes. It prints one line per check as it goes and ends with a line of the form `77 of 77 checks passed, 146 transactions, ...`.

The record is `deployments/sepolia/evidence.json`. To copy it out of a terminal, the driver also writes it as a few short text parts, compressed and with a hash, and names them at the end of the log. Print them one at a time and keep each of them whole:

```sh
tail -12 ~/fheif-run.log
cat deployments/sepolia/evidence.json.part-01
```

`python3 backend/pack.py unpack deployments/sepolia/evidence.json` puts the parts together again and checks the hash.

To rehearse on a local node first:

```sh
bash scripts/evidence-run.sh replay        # a few seconds
bash scripts/evidence-run.sh rehearsal     # about thirteen minutes, with real waiting, funding and returns
```

## If something goes wrong

| What the log shows | What to do |
| --- | --- |
| `the deployer balance is below the budget of this run; nothing was sent` | Nothing happened. Send more Sepolia ETH to the deployer, up to the printed budget, and run again |
| `set DEPLOYER_PK` or `set RPC_URL` | The environment file was not read in this shell. `source ~/fheif.env` and run again |
| `No module named venv` or `ensurepip` during setup | Install the `venv` and `pip` packages of the distribution for `python3`, remove `.venv/` and run `bash scripts/setup.sh` again |
| A line starting with `FAIL` | A step gave another result than the specification. The run goes on and ends as failed. Keep the log |
| `this run departs from the recorded one at step ...` | The driver and `deployments/anvil/artifacts.json` are not of the same revision. Pull the repository again |
| A timeout while waiting for a transaction | A transaction was not included in fifteen minutes. Run again with a higher tip, for example `TIP_WEI=1000000000`; the budget rises in proportion |
| Another error from the endpoint | Keep the log. Running the same command again starts over with fresh contracts, provided the deployer still holds the budget |

## After the run

The run was made on 2026-11-29; its account is [sepolia-evidence.md](sepolia-evidence.md).

1. The record is committed as `deployments/sepolia/evidence.json` and the documents of the run as `deployments/sepolia/documents/`, with an account of the run in `docs/sepolia-evidence.md`.
2. The README deployments table and the discussion topic are updated with the addresses.
3. Optional: verify the contracts on a block explorer. The compiler settings are in `foundry.toml` (solc 0.8.28, optimizer 200 runs, `via_ir`, EVM version cancun, no metadata hash).

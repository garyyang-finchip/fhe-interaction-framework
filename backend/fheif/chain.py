# SPDX-License-Identifier: CC0-1.0
"""A small driver for the ledger and registry: accounts, transactions, expected refusals."""

import json
import os
import pathlib
import time

from eth_account import Account
from eth_account.messages import encode_typed_data
from eth_utils import keccak
from web3 import Web3
from web3.exceptions import ContractLogicError, Web3Exception, Web3RPCError

ROOT = pathlib.Path(__file__).resolve().parents[2]
ANVIL_KEY = "0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80"
DEPLOYER_ROLE = "controller"
SETTLE_SECONDS = 1.5  # pause after a transaction on a public network, before the next read
RETRY_SECONDS = 4     # pause before a read on a public network is asked again
READ_ATTEMPTS = 30    # how many times such a read is asked before the run stops
TOP_UP_GAS = 2_000_000  # margin of a top-up, in gas, on a chain that is not a local test chain

OPERATION_TYPES = [
    ("scopeId", "bytes32"), ("policyVersion", "uint64"), ("keyContextId", "bytes32"), ("inputEpoch", "uint32"),
    ("outputEpoch", "uint32"), ("programHash", "bytes32"), ("viewId", "bytes32"), ("outputClass", "bytes32"),
    ("inputs", "bytes32[]"), ("requester", "address"), ("executor", "address"), ("nonce", "uint256"),
    ("validUntil", "uint64"),
]
DISCLOSURE_TYPES = [
    ("scopeId", "bytes32"), ("objectId", "bytes32"), ("viewId", "bytes32"), ("keyContextId", "bytes32"),
    ("keyEpoch", "uint32"), ("policyVersion", "uint64"), ("audience", "address"), ("deliveryKeyHash", "bytes32"),
    ("requester", "address"), ("nonce", "uint256"), ("validAfter", "uint64"), ("validUntil", "uint64"),
]
DOMAIN_TYPES = [("name", "string"), ("version", "string"), ("chainId", "uint256"), ("verifyingContract", "address")]


class Refused(Exception):
    pass


class Chain:
    def __init__(self, rpc_url, rehearse=False):
        self.w3 = Web3(Web3.HTTPProvider(rpc_url, request_kwargs={"timeout": 60}))
        self.chain_id = self.w3.eth.chain_id
        self.anvil = "anvil" in self.w3.client_version.lower()
        key = os.environ.get("DEPLOYER_PK") or (ANVIL_KEY if self.anvil else None)
        if key is None:
            raise SystemExit("set DEPLOYER_PK to the key of the funded deployer")
        self.deployer = Account.from_key(key)
        # A rehearsal treats a local test chain as a public one: it waits instead of moving the clock.
        self.local = self.anvil and not rehearse
        self.errors = {}
        self.transactions = []
        self.funding = []
        self.accounts = {}
        self.nonces = {}
        # Reads are made at a fixed block: the latest block on a local test chain; elsewhere the block
        # of the last transaction the driver saw included, so that a node behind it cannot answer.
        self.pin = "latest" if self.local else self.w3.eth.block_number

    # Reads

    def at_pin(self, read):
        """Runs `read(block)` at the pinned block. On a public network an endpoint may hand the read
        to a node that has not yet seen that block; such a node answers with an error and the read is
        asked again. A revert is an answer, not such an error, and is raised at once."""
        attempts = 1 if self.local else READ_ATTEMPTS
        for attempt in range(attempts):
            try:
                return read(self.pin)
            except ContractLogicError:
                raise
            except (Web3Exception, OSError, ValueError):
                if attempt == attempts - 1:
                    raise
                time.sleep(RETRY_SECONDS)

    def read(self, call, sender=None):
        """The result of a view call at the pinned block."""
        return self.at_pin(lambda block: call.call({"from": sender} if sender else {}, block_identifier=block))

    def balance(self, address):
        return self.at_pin(lambda block: self.w3.eth.get_balance(address, block))

    # Accounts

    def account(self, role):
        """The account of a role. The controller is the deployer itself. Every other role has a key
        derived from the deployer key, so that one account is funded by hand and one secret is kept."""
        if role not in self.accounts:
            if role == DEPLOYER_ROLE:
                self.accounts[role] = self.deployer
            else:
                self.accounts[role] = Account.from_key(keccak(b"fheif.example.role." + self.deployer.key + b"." + role.encode()))
        return self.accounts[role]

    def fees(self):
        """Fee fields of a transaction, and the most a unit of gas can cost under them."""
        block = self.at_pin(lambda pinned: self.w3.eth.get_block(pinned))
        self.block_gas_limit = block["gasLimit"]
        base = block.get("baseFeePerGas")
        if base is None:
            price = int(self.w3.eth.gas_price * 1.2) + 1
            return {"gasPrice": price}, price
        # A fixed tip, and a cap of twice the base fee plus the tip.
        tip = 1 if self.local else int(os.environ.get("TIP_WEI", "200000000"))
        ceiling = 2 * base + tip
        return {"maxFeePerGas": ceiling, "maxPriorityFeePerGas": tip}, ceiling

    def fund(self, role, wei):
        """Brings a role account up to an amount from the deployer."""
        account = self.account(role)
        balance = self.balance(account.address)
        if role == DEPLOYER_ROLE:
            if balance < wei:
                raise SystemExit(f"the deployer holds {balance} wei and its next transaction may cost {wei} wei")
            return
        if balance >= wei:
            return
        self._transfer(self.deployer, account.address, wei - balance, f"fund {role}", DEPLOYER_ROLE)

    def _transfer_gas(self, sender, to):
        """Gas limit of a plain transfer, as the node estimates it: a transfer to an account that
        does not exist yet costs more than one to an account that does where state creation is priced."""
        return int(self.at_pin(lambda block: self.w3.eth.estimate_gas({"from": sender, "to": to, "value": 1}, block)) * 1.25)

    def _transfer(self, sender, to, value, label, role):
        fields, _ = self.fees()
        gas = self._transfer_gas(sender.address, to)
        self._send_raw(sender, {"to": to, "value": value, "gas": gas, **fields}, label, role, self.funding)

    def _top_up(self, role, account, need, ceiling):
        """Sends a role account what it lacks for its next transaction, and a margin."""
        if self.balance(account.address) >= need:
            return
        self.fund(role, need if role == DEPLOYER_ROLE else (10**18 if self.local else need + TOP_UP_GAS * ceiling))

    def sweep(self):
        """Returns what the role accounts have left to the deployer. Does nothing on a local test chain."""
        if self.local:
            return
        for role, account in self.accounts.items():
            if role == DEPLOYER_ROLE:
                continue
            try:
                fields, ceiling = self.fees()
                balance = self.balance(account.address)
                if balance <= 21000 * ceiling:
                    continue
                gas = self._transfer_gas(account.address, self.deployer.address)
                left = balance - gas * ceiling
                if left <= 0:
                    continue
                self._send_raw(account, {"to": self.deployer.address, "value": left, "gas": gas, **fields},
                               f"return from {role}", role, self.funding)
            except Exception as error:  # what is left stays in the role account
                print(f"could not return the balance of {role}: {error}", flush=True)

    # Contracts

    def artifact(self, name):
        document = json.loads((ROOT / "out" / f"{name}.sol" / f"{name}.json").read_text())
        for item in document["abi"]:
            if item["type"] == "error":
                signature = f"{item['name']}({','.join(i['type'] for i in item['inputs'])})"
                self.errors[keccak(signature.encode())[:4].hex()] = item["name"]
        return document["abi"], document["bytecode"]["object"]

    def deploy(self, role, name, *arguments):
        abi, bytecode = self.artifact(name)
        factory = self.w3.eth.contract(abi=abi, bytecode=bytecode)
        receipt = self.send(role, factory.constructor(*arguments), f"deploy {name}")
        return self.w3.eth.contract(address=receipt["contractAddress"], abi=abi)

    def at(self, name, address):
        abi, _ = self.artifact(name)
        return self.w3.eth.contract(address=address, abi=abi)

    # Transactions

    def _nonce(self, address):
        if address not in self.nonces:
            self.nonces[address] = self.w3.eth.get_transaction_count(address, "pending")
        return self.nonces[address]

    def send(self, role, call, label):
        account = self.account(role)
        fields, ceiling = self.fees()
        # The limit is taken from the node's own estimate on the chain the run is made on. The estimate
        # is asked for without fee fields, so that the balance of the sender does not bound it.
        gas = min(int(self._estimate(call, account.address) * 1.25) + 20000, self.block_gas_limit)
        self._top_up(role, account, gas * ceiling, ceiling)
        transaction = call.build_transaction({
            "from": account.address,
            "nonce": self._nonce(account.address),
            "chainId": self.chain_id,
            "gas": gas,
            **fields,
        })
        return self._send_raw(account, transaction, label, role, self.transactions)

    def _estimate(self, call, sender):
        """The node's estimate. A public endpoint may answer from a node that has not yet seen the
        block of the transaction before, so a failed estimate is asked for again a few times."""
        attempts = 1 if self.local else 4
        for attempt in range(attempts):
            try:
                return self.at_pin(lambda block: call.estimate_gas({"from": sender}, block_identifier=block))
            except (ContractLogicError, Web3RPCError, OSError):
                if attempt == attempts - 1:
                    raise
                time.sleep(RETRY_SECONDS)

    def _send_raw(self, account, transaction, label, role, record):
        transaction.setdefault("nonce", self._nonce(account.address))
        transaction.setdefault("chainId", self.chain_id)
        signed = account.sign_transaction(transaction)
        tx_hash = signed.hash
        for attempt in range(5):
            try:
                self.w3.eth.send_raw_transaction(signed.raw_transaction)
                break
            except Web3RPCError as error:
                if "already known" in str(error).lower() or "nonce too low" in str(error).lower():
                    break
                raise
            except (OSError, Web3Exception):
                if attempt == 4:
                    raise
                time.sleep(5)
        self.nonces[account.address] = transaction["nonce"] + 1
        receipt = self.w3.eth.wait_for_transaction_receipt(tx_hash, timeout=900, poll_latency=0.1 if self.local else 3)
        if receipt["status"] != 1:
            raise RuntimeError(f"{label}: transaction {'0x' + bytes(tx_hash).hex()} failed")
        if not self.local:
            # A public endpoint may answer from a node that has not seen the block yet.
            self.pin = max(self.pin, receipt["blockNumber"])
            time.sleep(SETTLE_SECONDS)
        record.append({
            "label": label,
            "role": role,
            "hash": "0x" + bytes(tx_hash).hex(),
            "block": receipt["blockNumber"],
            "gasUsed": receipt["gasUsed"],
            "feeWei": str(receipt["gasUsed"] * receipt.get("effectiveGasPrice", 0)),
        })
        return receipt

    def refusal(self, role, call):
        """The name of the error a call would be refused with, or None if it would go through."""
        try:
            self.read(call, self.account(role).address)
        except ContractLogicError as error:
            data = getattr(error, "data", None) or ""
            selector = data[2:10] if isinstance(data, str) and data.startswith("0x") else ""
            return self.errors.get(selector, f"unknown error {data[:10]}"), data
        return None, None

    # Time

    def latest(self):
        """The latest block, from a node that has seen at least the pinned block."""
        while True:
            block = self.at_pin(lambda pinned: self.w3.eth.get_block("latest"))
            if self.local or block["number"] >= self.pin:
                return block
            time.sleep(2)

    def now(self):
        """The time of the pinned block. A request made valid from this time is valid at every block
        the driver reads at, and in every block that can include its next transaction."""
        return self.at_pin(lambda pinned: self.w3.eth.get_block(pinned))["timestamp"]

    def advance(self, seconds):
        """Lets `seconds` pass: on a local test chain by moving its clock, elsewhere by waiting."""
        if self.local:
            self.w3.provider.make_request("evm_increaseTime", [seconds])
            self.w3.provider.make_request("evm_mine", [])
        else:
            deadline = self.now() + seconds
            while True:
                block = self.latest()
                if block["timestamp"] > deadline:
                    break
                time.sleep(6)
            # Reads after the wait are made at a block whose time is past the deadline.
            self.pin = max(self.pin, block["number"])

    # Typed data

    def typed(self, ledger_address, primary, message):
        types = OPERATION_TYPES if primary == "OperationRequest" else DISCLOSURE_TYPES
        return encode_typed_data(full_message={
            "types": {
                "EIP712Domain": [{"name": n, "type": t} for n, t in DOMAIN_TYPES],
                primary: [{"name": n, "type": t} for n, t in types],
            },
            "primaryType": primary,
            "domain": {
                "name": "FHE Interaction Framework",
                "version": "1",
                "chainId": self.chain_id,
                "verifyingContract": ledger_address,
            },
            "message": message,
        })

    def digest(self, signable):
        return keccak(b"\x19" + signable.version + signable.header + signable.body)

    def sign(self, role, signable):
        return bytes(self.account(role).sign_message(signable).signature)

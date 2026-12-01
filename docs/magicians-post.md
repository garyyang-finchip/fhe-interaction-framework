# Ethereum Magicians first post

Posted on 2026-11-28 as topic 30542 with the title `Draft ERC: FHE Interaction Framework (FHE-IF)`, renamed on 2026-11-29 after the number was assigned:

https://ethereum-magicians.org/t/erc-8525-fhe-interaction-framework-fhe-if/30542

Category: ERCs

Title:

```text
ERC-8525: FHE Interaction Framework (FHE-IF)
```

Body, everything below the line. It is the text of the first post with the pull request link added at the end of the Reference implementation section on the same day, and the Sepolia deployment added before it on 2026-11-29 and replaced on 2026-12-01.

---

This topic is the discussion thread for a draft ERC, **FHE Interaction Framework (FHE-IF)**.

## Summary

FHE-IF is a framework for interactions that are computed on fully homomorphically encrypted (FHE) objects: several parties submit, pass on, compute on and update protected objects that nobody decrypts on the way, and information is released to named audiences on valid authority, under declared trust conditions and with recorded evidence. Subjects are accounts of any kind; autonomous agents are the main intended users.

The draft fixes how the objects of such an interaction are identified, bound to each other, authorized, recorded and refused. It does not fix an encryption scheme, parameters, a key generation protocol, a proof system or a place where ciphertexts are kept. Those are declared by a profile and a key context, and the same rules apply whatever they declare.

Every step of an interaction answers one question in full: in which scope, under which rules, with which key context and epoch, on which objects, by whom, with what evidence, and released as which view to whom.

## Why

Encryption of stored and transmitted data ends where computation starts: a party that is to compute on data is given the data. FHE removes that step, and execution environments that compute on ciphertexts for smart contracts exist, each with its own handles, access lists and decryption service. What they do not share is a way to say which activity a ciphertext belongs to, who may move that activity forward, what counts as its state, and who may learn which part of it.

- Protection stops at the asset. Confidential balances and encrypted messages are defined; an interaction in which several parties keep computing on values that nobody decrypts on the way is not.
- Encrypted is taken for correct. A scheme defines that a decryption equals the function of the inputs under stated conditions. It does not show that an executor nobody trusts ran the function it was asked to run.
- A role is taken for a key. Calling an account an auditor enforces nothing. Whoever holds a whole decryption key decrypts whatever was encrypted under it, on or off any ledger.
- Privacy is one switch. In practice a client may learn a result and not the losing offers, an auditor an approved record, the public that something was concluded. These are different outputs for different audiences, and none of them includes another.
- Rules and keys change while work is in flight. A member leaves, a rule is tightened, a key is rotated, an authorization is revoked after a request and before the decryption. Information that was released cannot be taken back.
- Schemes differ and will change. Exact and approximate arithmetic, bits and integers, single keys, shared keys and several keys cannot be mixed by assuming that they agree.

## What the draft specifies

- **Eight kinds of object.** Activity scope, crypto profile, key context with its key epochs, protected object, policy version with its authorizer, operation, disclosure under a disclosure view, item of evidence. An organisation or a group is not one of them: scope, key context and organisation are three separate boundaries, one key context can serve several scopes, and nothing is inherited from an organisation by a scope.
- **Crypto profiles.** A profile is the semantic contract of one way of computing on protected objects: data semantics (exact or approximate), encoding, programs, correctness conditions, limits, security statements, compatibility. Three evaluation classes are named: homomorphic, mixed, and test-only, which is public about protecting nothing. An object of an unknown or another profile is refused, not converted.
- **Two independent flows.** An operation is requested, admitted, executed on ciphertexts by a party that needs no decryption capability, and accepted; its outputs are objects that later operations use while they stay encrypted. A disclosure of one object under one view to one audience is requested, authorized, and released by the holders of decryption capability.
- **Disclosure views.** A view states what a release contains: from which objects, by which program, with which complete output. A release is a whole view output and nothing else, so the boundary of what an audience learns is where the cryptography is. "Public" is an audience. There are no levels and no view includes another.
- **Authority checked at the release.** Each holder asks the ledger again in the block in which it commits to contribute. A revocation, an expiry, a pause or a new policy version that reaches the ledger before the last required attestation stops the release.
- **Capabilities.** Eight named powers (submit an input, request an operation, execute one, accept a result, request a disclosure, receive a view, approve a disclosure, anchor a record), with no ranking and no containment. The ledger holds no table of members: it asks the authorizer of the policy version and takes the answer.
- **Policy versions.** A later version only narrows authority over earlier objects, unless the first version of the scope reserved the right to govern. Requests in flight end with the version they were admitted under and are asked again.
- **Key epochs.** Each epoch has its own material, access structure, holders and release quorum, a status (active, retired, revoked), and a declared way of carrying earlier objects over: retain, convert or reset.
- **Evidence per proposition.** An item of evidence records who supports which proposition (an input is well formed, an operation is correct, a decryption is correct, a disclosure is authorized) by which mechanism (self-declaration, re-execution, a committee, a zero-knowledge proof, an attestation of a trusted execution environment, an optimistic challenge, a designated verifier, the state of the ledger, or none). There is no "verified" flag and mechanisms are not ranked.
- **Records.** A scope chooses whether its records are fields of the ledger or salted commitments and batch roots that are opened to whoever is entitled.
- **Signed requests.** Operation and disclosure requests are EIP-712 typed data whose digest is the identifier of the request. A request is admitted once, on one ledger and one chain, and contract accounts sign through ERC-1271.
- **Conformance statement.** An implementation states what it provides in four parts that are not levels of one another: base, enforcement (by what each action is enforced: separate keys, threshold shares, a restricted cryptographic capability, a trusted executor, or admission by the ledger only), evidence and records.

## What it leaves out

Encryption schemes and their parameters, key generation and resharing protocols, proof systems, the encoding of ciphertexts, transport between parties, and where ciphertexts are kept. The ledger knows an object by a 32-byte commitment.

## Relation to existing proposals

- ERC-7984 defines confidential fungible balances whose amounts are pointers and leaves their resolution to the implementation. Such a balance can be an object of a scope; FHE-IF adds the scope, the rules, the views and the records that a token interface leaves open.
- ERC-7627 defines encrypted messages between two accounts, which the recipient decrypts. A message that is to be computed on while encrypted is an input here.
- ERC-8338 separates the encryption of a stored skill package from execution privacy and names the latter as later work. A program of this framework can be the protected execution of such a package.
- Existing execution environments for encrypted computation can be described by a profile and a key context, with their access lists and decryption services behind an authorizer and a set of holders.

The core of the draft depends on ERC-165, EIP-712 and ERC-1271.

## Reference implementation

Repository:

https://github.com/garyyang-finchip/fhe-interaction-framework

- `FHEIFRegistry` and `FHEIFLedger`, with no owner, no upgrade path and no privileged account, and an example authorizer that is a table of grants.
- 132 Foundry tests. JSON Schemas of the documents, example documents, and vectors produced by a second implementation outside Solidity and replayed against the contracts.
- An example backend on a threshold variant of BFV over bits (OpenFHE): the holders generate the key jointly, each in a process of its own that reads only its own share; the executor runs with the public evaluation key and no share.
- One case run end to end against the contracts, 146 transactions and 78 checks: two suppliers submit encrypted quotes and a client an encrypted cap; an executor finds the lower quote, checks it against the cap and derives one view per audience in three rounds with no decryption in between; a second account re-executes every round; each audience receives its own view from the three holders. The run continues through refusals, a release stopped by a revocation between two attestations, expiry, a pause, a policy update with requests in flight, and a change of key epoch after a supplier leaves.

The record of that run states what it does not show: all roles were processes on one machine, inputs were not proven well formed, partial decryptions were not proven correct, and no conversion between key epochs was performed.

Sepolia deployment, 2026-12-01, with the same case replayed against it from the recorded steps of the run of revision 0.2.0 (146 transactions, blocks 12249515 to 12249684; 80 of 80 checks with the result the specification gives; nothing computed during the replay):

- `FHEIFRegistry`: https://eth-sepolia.blockscout.com/address/0x41b126463FAc97eB2B612950482c13d232Ac4cdA
- `FHEIFLedger`: https://eth-sepolia.blockscout.com/address/0x6495168C35C874121Db12311F91e2DC2596Ed38b
- `FHEIFGrantAuthorizer`: https://eth-sepolia.blockscout.com/address/0xc0db30b7dD6287ecBFBdAf3d7B7Dac3227ea0C2E
- Record, addresses, phases and cost: https://github.com/garyyang-finchip/fhe-interaction-framework/blob/main/docs/sepolia-evidence.md

Pull request: https://github.com/ethereum/ERCs/pull/2239

## Open questions

1. **A release is a whole view output.** Each audience gets an object of its own, derived by a program, and holders contribute only to whole objects. That costs one more operation per audience. Is that the right place for the boundary, or is there a case for releasing part of an object that a profile can enforce?
2. **Attestation by each holder.** Every holder commits on the ledger before it contributes, which makes a revocation effective until the last required attestation and costs one transaction per holder and release. Should a threshold service be able to attest once for its members, and what would it have to show?
3. **Requests in flight.** A new policy version ends what was admitted under the earlier one. Is asking again the right rule for long-running operations, or is a declared carry-over needed?
4. **Successor right.** A scope declares in its first version whether later versions only narrow or may govern earlier objects. Are two values enough?
5. **Carry-over between key epochs.** Retain, convert and reset are declared per epoch. The reference backend retains and performs no conversion. What evidence should a conversion carry so that an object of the new epoch can be relied on as the earlier one?
6. **Evidence vocabulary.** Six propositions and nine mechanisms are named, and mechanisms are open. Which propositions are missing for the proof systems and verifiable decryption schemes in use today?
7. **Existing environments.** Does the mapping to a profile, a key context, an authorizer and a set of holders describe coprocessor and rollup designs for encrypted computation faithfully, and where does it not fit?
8. **Committed records.** Salted commitments and batch roots hide the fields of a record and leave timing and the sending accounts visible. Is that the right minimum for the framework to define?

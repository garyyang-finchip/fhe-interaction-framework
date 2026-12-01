# Decision log

The decisions behind the specification. A first framework was drafted, reviewed twice before any code was written, and the rulings of those reviews were merged. Each entry gives the decision and what it means in the specification and the code. Choices made while implementing, which the reviews did not settle, are listed apart at the end.

## Name

The proposal was first sketched as "FHE Communication Protocol". Review moved it to **FHE Interaction Framework**: what is defined is not a pipe for encrypted messages, which exists elsewhere and needs no homomorphic encryption, and not a protocol in the sense of an algorithm or a wire format. The spelled-out form is longer than the 44 characters a title may have, so the title keeps the abbreviation and the description spells it out. The short name is **FHE-IF**; interfaces and contracts carry `IFHEIF` and `FHEIF`; well-known identifiers are named `fheif.*`; the repository is `fhe-interaction-framework`.

## D1. What is being defined

Interactions that are computed on encrypted objects: several parties submit, pass on, compute on and update protected objects, and information is released to named audiences on valid authority. The framework fixes how the objects of such an interaction are identified, bound, authorized, recorded and refused. Confidentiality, correctness and authority are three statements that are declared separately and never derived from one another.

Three corrections to the first sketch shaped everything after it. A scheme gives confidentiality of what is computed on, and by its definition a decryption that equals the function of the inputs under stated conditions; it does not show that an untrusted executor ran the function it was asked to run. The picture of a transform into another space holds for "operations correspond" and no further: the relation need not be linear, dimension preserving or of equal cost for every function. And a decryption privilege is not a property of a role: it is where keys and shares are.

## D2. What counts as homomorphic evaluation

Declared stage by stage. A deployment may combine homomorphic evaluation with multi-party computation, trusted execution environments and proof systems, and states for each stage what is visible to whom and on what trust. A stage declared as homomorphic evaluation must not require the evaluating party to obtain the plaintext of the protected data of that stage; a computation that decrypts inside a trusted environment is not declared as such. A profile carries one of three evaluation classes: homomorphic, mixed, test-only.

The first sketch drew the line around whole systems and would have excluded the mixed systems in production. Declaring per stage keeps them in and keeps the word honest.

## D3. Shared protected state

Supported, not required. An interaction may be a single request and a single result. Where an activity keeps state, outputs of accepted operations are objects that later operations take as inputs while they stay encrypted.

## D4. Three boundaries, eight objects

Organisation, activity scope and key context are three boundaries. The first sketch had one "domain" that bound membership, rules and keys together, which makes every member a reader of everything under the key. In the specification an organisation is not an object at all, a scope holds rules, a key context holds a key arrangement, and the two are related many to many through admission.

Eight kinds of object: activity scope, crypto profile, key context with key epochs, protected object, policy version with its authorizer, operation, disclosure under a disclosure view, item of evidence. A channel object of the first sketch was dropped: several scopes express it.

A **disclosure view** is a first-class object: from which objects, by which program, with which complete output. A release is a whole view output. "Aggregate" or "predicate" as a field of a disclosure would not say which inputs, which function, or whether a result was ever cleared for release.

## D5. Capabilities

Named, without ranking and without containment. The first sketch numbered them, which reads as levels. The specification names eight: submit an input, request an operation, execute an operation, accept a result, request a disclosure, receive a view, approve a disclosure, anchor a record.

Three things that the first sketch had under one "key governance" capability are separate: controlling a key context (opening and revoking epochs), holding a share (being a holder of an epoch), and approving a disclosure (a capability under the policy). None implies another, and the controller of a key context cannot release.

## D6. Key arrangements

The five arrangements of the first sketch (threshold custody, shares held by members, several keys, derived keys, trusted hardware) are examples that can be combined, not an enumeration. A key context descriptor states four things separately: control of the key, access structure of decryption, custody and execution environment, conversion. A rule of the first sketch that an upper layer derives the keys of a lower one was deleted: such a structure exists only where a profile declares the construction.

Conformance is stated in four parts that are not levels of one another: base, enforcement, evidence, records. The three graded levels of the first sketch were dropped, because a mechanism that is declared rates nothing.

## D7. Evidence

An item of evidence is a proposition with a mechanism: who supports which proposition about which subject, by what. Several items can stand for one subject. There is no flag that says "verified" and a ledger must not derive one. A statement that no evidence exists, and a self-declaration, are recorded as what they are.

## D8. Records

A record that can be authenticated is required. Public fields are not: a scope chooses between open records and committed ones (salted commitments, batch roots with membership proofs). A record without plaintext still shows who works with whom.

## D9. Data semantics and correctness conditions

Declared separately. Exact data semantics says what a result means; it does not say under which conditions a decryption is correct or what the release of decrypted results does to the key. A profile states its parameters, its correctness assumption, the model under which results are released and the protection it applies. The specification does not claim that noise grows with every operation of every scheme, and it sets no limit on the size of an object.

## D10. Where ciphertexts are kept

Not prescribed. Ciphertexts on a chain are not forbidden; the ledger needs the commitment of an object and nothing else. The first sketch forbade them.

## D11. No table of members in the core

The ledger asks one question of one contract, the authorizer of the policy version, and takes the answer. A fixed table of members would exclude open participation, temporary qualification, credentials and decisions of groups. The table of grants moved to the reference implementation as an example module, `FHEIFGrantAuthorizer`.

## D12. Relation to the information flow proposal

Independent, with an optional mapping: a mode of an information flow can name a scope as its boundary. The same holds for groups, collective decisions, disputes and task settlement: each is an optional binding, none is required, and none gives a capability or decryption capability by itself.

## D13. Dependencies

ERC-165, EIP-712 and ERC-1271. Requests are typed data whose digest is their identifier, so that any party computes it off the ledger and an agent signs without sending a transaction; agents are commonly contract accounts. A clock interface is not required: a key epoch is a version and not a clock, and times are plain timestamps.

Proposals that are not merged in the ERCs repository are neither linked nor depended on.

## D14. What the reference implementation has to show

One case end to end with a backend that computes on ciphertexts and in which no party holds the whole key: rounds of computation with no decryption in between, one view per audience, the refusals, and the changes while work is in flight (revocation, expiry, pause, policy update, change of key epoch). A stand-in that computes on plain bits may exercise the same flow, registered under the test-only class and labelled as not confidential in everything it writes.

Both exist: `openfhe` and `test-only` in `backend/`, and the record of the run says what it does not show.

## D15. Useful work

Operations and evidence can be read by systems that account for work. Whether work was wanted, useful or to be paid is theirs to decide. The specification says this in one sentence of its rationale and defines nothing about it.

## Choices made while implementing

**A capability to execute.** The reviewed list had no power for "who may submit a result". `fheif.capability.execute-operation` was added, and a request may name one executor.

**A release is a whole object.** One act: an accepted object is released as a whole to one audience. Different audiences get different objects, each derived by an operation. This is how "a view is an output first and a key matter second" is made checkable.

**Admission only.** Where evaluation material is public, anybody computes on ciphertexts. What the ledger controls is which results become objects. The list of what a boundary is enforced by therefore has the entry "admission by the ledger only".

**Approvals.** How many approvals a release needs is a second question to the authorizer (`requiredApprovals`), by class, view and audience, and the answer under a later policy version can only be higher for earlier objects.

**Authority at the release.** Each holder attests on the ledger before it contributes (`attestRelease`), and the ledger checks the whole authority again in that call. A revocation, an expiry, a pause, a revoked epoch or a new policy version that reaches the ledger before the last required attestation stops the release. Since revision 0.2.0 no holder contributes before the attestation that completes the quorum; see below.

**Requests in flight end with their policy version.** An operation or a disclosure admitted under a version that is superseded takes no further step and is asked again. One rule and one outcome instead of a rule for every combination of old request and new policy.

**Earlier objects are not opened wider.** Under the successor right `NARROW_ONLY` the answer for an earlier object is the conjunction of the answer of its home version and of the current one. A scope that wants later versions to govern says `GOVERN` in its first version.

**Identifiers.** Operation and disclosure identifiers are the EIP-712 digests of their requests; every other identifier is derived from what it binds, with the chain and the contract in it, so that nothing can be registered twice or moved.

**No owner.** Registry and ledger have no owner, no upgrade path and no privileged account.

**Conversion between key epochs.** `CONVERT` is specified and the ledger rule is implemented and tested. The example backend performs no conversion, and the documents say so.

**Roles as processes.** The example backend separates roles by operating-system process and directory on one machine. It proves no input well formed and no partial decryption correct. The conformance statement and the record of the run state all three.

**Evidence on a public network is a replay.** The run with real ciphertexts is made on a local node and records every step of the backend. The run on a public network sends the same transactions with the commitments of the recorded objects and computes nothing, so that it needs no encryption library where it runs; its record says so.

## Revisions after review

**0.2.0: contributions follow the quorum, not the holder's own attestation.** Raised on the discussion topic, 2026-11-30. Revision 0.1.x let a holder contribute once its own attestation was included. In the audit case a revocation after the first attestation stopped the record, but the auditor already held the first holder's contribution and, for that object, needed fewer holders than the epoch requires; a departed holder also keeps its share. Revision 0.2.0 has a holder contribute only once the disclosure is `RELEASED`, that is, after the attestation that completes the release quorum, and not to a disclosure that is `REFUSED` or `EXPIRED`. The ledger already moved a disclosure to `RELEASED` at that attestation and signals it with `DisclosureReleased`, so no interface, transaction or contract changed. Waiting for the quorum costs no liveness: an audience obtains nothing before it has every required contribution in either case, and a holder that never attests lets the request expire, as before. Two alternatives were set aside: a choice between both rules per deployment, which would keep the weaker rule available, and keeping the rule with a note, which would leave the case open.

Departed holders are addressed in Security Considerations and not by a mechanism: revoking an epoch stops releases through the ledger, not decryption by holders acting together outside it. Earlier objects are closed to a departed holder only by conversion to an epoch it holds no share of or by resharing the key, which depends on old shares being erased; both are outside this specification.

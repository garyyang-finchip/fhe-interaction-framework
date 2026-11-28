// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.20;

import "./FHEIFBase.sol";

contract FHEIFEvidenceTest is FHEIFBase {
    bytes32 internal state;

    function setUp() public override {
        super.setUp();
        state = _state();
    }

    function test_EvidenceNamesPropositionMechanismAndAttester() public {
        bytes32 operationId = ledger.objectOf(state).originId;
        vm.prank(auditor);
        uint256 index = ledger.recordEvidence(
            operationId, FHEIF.PROP_OPERATION_CORRECT, FHEIF.MECH_REEXECUTION, keccak256("report"), "ipfs://report"
        );
        assertEq(index, 0);
        Evidence memory evidence = ledger.evidenceAt(operationId, 0);
        assertEq(evidence.proposition, FHEIF.PROP_OPERATION_CORRECT);
        assertEq(evidence.mechanism, FHEIF.MECH_REEXECUTION);
        assertEq(evidence.attester, auditor);
        assertEq(evidence.payloadHash, keccak256("report"));
    }

    function test_SeveralMechanismsForOneSubject() public {
        vm.prank(supplierA);
        ledger.recordEvidence(state, FHEIF.PROP_INPUT_WELL_FORMED, FHEIF.MECH_SELF_DECLARED, bytes32(0), "");
        vm.prank(auditor);
        ledger.recordEvidence(state, FHEIF.PROP_OPERATION_CORRECT, FHEIF.MECH_REEXECUTION, keccak256("r"), "");
        vm.prank(client);
        ledger.recordEvidence(state, FHEIF.PROP_BUSINESS_ACCEPTED, FHEIF.MECH_DESIGNATED_VERIFIER, bytes32(0), "");
        assertEq(ledger.evidenceCount(state), 3);
        assertEq(ledger.evidenceAt(state, 0).mechanism, FHEIF.MECH_SELF_DECLARED);
        assertEq(ledger.evidenceAt(state, 2).attester, client);
    }

    function test_AStatementOfNoEvidenceIsRecordedAsSuch() public {
        vm.prank(executor);
        ledger.recordEvidence(state, FHEIF.PROP_DECRYPTION_CORRECT, FHEIF.MECH_NONE, bytes32(0), "");
        assertEq(ledger.evidenceAt(state, 0).mechanism, FHEIF.MECH_NONE);
    }

    function test_EvidenceNeedsAKnownSubject() public {
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.UnknownSubject.selector, bytes32("nothing")));
        ledger.recordEvidence(bytes32("nothing"), FHEIF.PROP_OPERATION_CORRECT, FHEIF.MECH_ZK_PROOF, bytes32(0), "");
        vm.expectRevert(IFHEIFLedger.InvalidRequest.selector);
        ledger.recordEvidence(state, bytes32(0), FHEIF.MECH_ZK_PROOF, bytes32(0), "");
    }

    function test_EvidenceChangesNoState() public {
        bytes32 quote = _input(supplierA, CLASS_QUOTE, keccak256("q"));
        OperationRequest memory request = _operation(PROGRAM_BEST, bytes32(0), CLASS_STATE, _one(quote));
        vm.prank(client);
        bytes32 operationId = ledger.requestOperation(request);
        vm.prank(executor);
        bytes32 output = ledger.submitResult(operationId, _outputs(keccak256("s2")))[0];
        // The executor vouches for itself. The result is still only proposed.
        vm.prank(executor);
        ledger.recordEvidence(operationId, FHEIF.PROP_OPERATION_CORRECT, FHEIF.MECH_SELF_DECLARED, bytes32(0), "");
        assertEq(uint8(ledger.operationOf(operationId).status), uint8(OperationStatus.RESULT_SUBMITTED));
        assertEq(uint8(ledger.objectOf(output).status), uint8(ObjectStatus.PROPOSED));
    }

    // Committed records

    function test_AnchorAndOpenACommittedRecord() public {
        vm.prank(controller);
        _grant(auditor, FHEIF.CAP_ANCHOR_RECORD, 0, FHEIF.KIND_DISCLOSURE_RECORD);
        bytes32 recordHash = keccak256("the full record, kept off the ledger");
        bytes32 salt = keccak256("high entropy");
        bytes32 commitment = keccak256(abi.encode(recordHash, salt));
        vm.prank(auditor);
        ledger.anchorRecord(scopeId, FHEIF.KIND_DISCLOSURE_RECORD, commitment);
        Anchor memory anchor = ledger.anchorOf(commitment);
        assertEq(anchor.scopeId, scopeId);
        assertEq(anchor.anchoredBy, auditor);
        assertTrue(ledger.verifyRecordOpening(commitment, recordHash, salt));
        assertFalse(ledger.verifyRecordOpening(commitment, recordHash, bytes32("guess")));
        // Evidence can refer to an anchored record.
        ledger.recordEvidence(commitment, FHEIF.PROP_DISCLOSURE_AUTHORIZED, FHEIF.MECH_COMMITTEE, bytes32(0), "");
    }

    function test_AnchorNeedsCapabilityForItsKind() public {
        vm.prank(controller);
        _grant(auditor, FHEIF.CAP_ANCHOR_RECORD, 0, FHEIF.KIND_DISCLOSURE_RECORD);
        vm.prank(auditor);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.NotAuthorized.selector, auditor, FHEIF.CAP_ANCHOR_RECORD));
        ledger.anchorRecord(scopeId, FHEIF.KIND_BATCH_ROOT, keccak256("root"));
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.NotAuthorized.selector, stranger, FHEIF.CAP_ANCHOR_RECORD));
        ledger.anchorRecord(scopeId, FHEIF.KIND_DISCLOSURE_RECORD, keccak256("c"));
    }

    function test_ACommitmentIsAnchoredOnce() public {
        vm.prank(controller);
        _grant(auditor, FHEIF.CAP_ANCHOR_RECORD, 0, 0);
        vm.prank(auditor);
        ledger.anchorRecord(scopeId, FHEIF.KIND_DISCLOSURE_RECORD, keccak256("c"));
        vm.prank(auditor);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.RequestAlreadyUsed.selector, keccak256("c")));
        ledger.anchorRecord(scopeId, FHEIF.KIND_DISCLOSURE_RECORD, keccak256("c"));
    }

    function test_BatchRootAndMembership() public view {
        bytes32 a = keccak256("leaf-a");
        bytes32 b = keccak256("leaf-b");
        bytes32 c = keccak256("leaf-c");
        bytes32 d = keccak256("leaf-d");
        bytes32 ab = a < b ? keccak256(abi.encode(a, b)) : keccak256(abi.encode(b, a));
        bytes32 cd = c < d ? keccak256(abi.encode(c, d)) : keccak256(abi.encode(d, c));
        bytes32 root = ab < cd ? keccak256(abi.encode(ab, cd)) : keccak256(abi.encode(cd, ab));
        assertTrue(ledger.verifyBatchMembership(root, c, _two(d, ab)));
        assertTrue(ledger.verifyBatchMembership(root, a, _two(b, cd)));
        assertFalse(ledger.verifyBatchMembership(root, keccak256("leaf-e"), _two(d, ab)));
    }

    function testFuzz_RecordOpening(bytes32 recordHash, bytes32 salt, bytes32 other) public view {
        bytes32 commitment = keccak256(abi.encode(recordHash, salt));
        assertTrue(ledger.verifyRecordOpening(commitment, recordHash, salt));
        if (other != salt) assertFalse(ledger.verifyRecordOpening(commitment, recordHash, other));
    }
}

// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.20;

import "./FHEIFBase.sol";

/// A later policy version and objects accepted before it.
contract FHEIFPolicyTest is FHEIFBase {
    FHEIFGrantAuthorizer internal second;
    bytes32 internal state;

    function setUp() public override {
        super.setUp();
        state = _state();
        second = new FHEIFGrantAuthorizer(address(registry));
    }

    function _secondGrant(address subject, bytes32 capability, bytes32 classId, bytes32 resource) internal {
        vm.prank(controller);
        second.grant(scopeId, _terms(subject, capability, classId, resource));
    }

    function _update(SuccessorRight right) internal {
        vm.prank(controller);
        registry.updatePolicy(scopeId, PolicyInit(keccak256("policy-2"), address(second), right));
    }

    function test_LaterVersionCannotWidenWhoReceivesEarlierObjects() public {
        // Version 2 lets a stranger receive the state as it is. Version 1 never did.
        _update(SuccessorRight.NARROW_ONLY);
        _secondGrant(stranger, FHEIF.CAP_REQUEST_DISCLOSURE, 0, auditView);
        _secondGrant(stranger, FHEIF.CAP_RECEIVE_VIEW, 0, auditView);
        DisclosureRequest memory request = _disclosure(state, auditView, stranger, stranger);
        vm.prank(stranger);
        vm.expectRevert(
            abi.encodeWithSelector(IFHEIFLedger.NotAuthorized.selector, stranger, FHEIF.CAP_REQUEST_DISCLOSURE)
        );
        ledger.requestDisclosure(request);
    }

    function test_LaterVersionCanNarrow() public {
        // Version 2 grants the auditor nothing: the auditor of version 1 loses the release.
        _update(SuccessorRight.NARROW_ONLY);
        DisclosureRequest memory request = _disclosure(state, auditView, auditor, auditor);
        vm.prank(auditor);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.NotAuthorized.selector, auditor, FHEIF.CAP_REQUEST_DISCLOSURE));
        ledger.requestDisclosure(request);
    }

    function test_WhatBothVersionsAllowProceeds() public {
        _update(SuccessorRight.NARROW_ONLY);
        _secondGrant(auditor, FHEIF.CAP_REQUEST_DISCLOSURE, 0, auditView);
        _secondGrant(auditor, FHEIF.CAP_RECEIVE_VIEW, 0, auditView);
        DisclosureRequest memory request = _disclosure(state, auditView, auditor, auditor);
        vm.prank(auditor);
        bytes32 id = ledger.requestDisclosure(request);
        // Version 2 asks for no approval; version 1 asked for two, and that still holds for its objects.
        assertEq(ledger.disclosureOf(id).approvalsRequired, 2);
        assertEq(uint8(ledger.disclosureOf(id).status), uint8(DisclosureStatus.REQUESTED));
    }

    function test_LaterVersionCannotWidenWhatIsComputedFromEarlierObjects() public {
        // A new program over the earlier state, allowed by version 2 only.
        bytes32 newProgram = keccak256("example.program.everything");
        _update(SuccessorRight.NARROW_ONLY);
        _secondGrant(stranger, FHEIF.CAP_REQUEST_OPERATION, 0, newProgram);
        OperationRequest memory request = _operation(newProgram, bytes32(0), CLASS_STATE, _one(state));
        request.requester = stranger;
        vm.prank(stranger);
        vm.expectRevert(
            abi.encodeWithSelector(IFHEIFLedger.NotAuthorized.selector, stranger, FHEIF.CAP_REQUEST_OPERATION)
        );
        ledger.requestOperation(request);
    }

    function test_NewObjectsFollowTheNewVersionAlone() public {
        _update(SuccessorRight.NARROW_ONLY);
        _secondGrant(stranger, FHEIF.CAP_SUBMIT_INPUT, 0, 0);
        _secondGrant(stranger, FHEIF.CAP_REQUEST_DISCLOSURE, 0, auditView);
        _secondGrant(stranger, FHEIF.CAP_RECEIVE_VIEW, 0, auditView);
        vm.prank(stranger);
        bytes32 fresh = ledger.submitInput(InputSubmission(scopeId, keyContextId, 1, CLASS_STATE, keccak256("fresh"), ""));
        assertEq(ledger.objectOf(fresh).policyVersion, 2);
        DisclosureRequest memory request = _disclosure(fresh, auditView, stranger, stranger);
        vm.prank(stranger);
        bytes32 id = ledger.requestDisclosure(request);
        assertEq(uint8(ledger.disclosureOf(id).status), uint8(DisclosureStatus.AUTHORIZED));
    }

    function test_ReservedRightLetsALaterVersionGovern() public {
        // A scope whose first version says so from the start.
        vm.startPrank(stranger);
        bytes32 open = registry.createScope(
            bytes32("open"),
            keccak256("d"),
            "",
            FHEIF.RECORD_OPEN,
            PolicyInit(keccak256("p1"), address(authorizer), SuccessorRight.GOVERN)
        );
        registry.admitKeyContext(open, keyContextId);
        bytes32 asIs = registry.defineView(open, FHEIF.PROGRAM_IDENTITY, keccak256("as-is"), keyContextId, new bytes32[](0));
        authorizer.grant(open, _terms(stranger, FHEIF.CAP_SUBMIT_INPUT, 0, 0));
        bytes32 object = ledger.submitInput(InputSubmission(open, keyContextId, 1, CLASS_QUOTE, keccak256("q"), ""));
        registry.updatePolicy(open, PolicyInit(keccak256("p2"), address(second), SuccessorRight.NARROW_ONLY));
        second.grant(open, _terms(auditor, FHEIF.CAP_REQUEST_DISCLOSURE, 0, asIs));
        second.grant(open, _terms(auditor, FHEIF.CAP_RECEIVE_VIEW, 0, asIs));
        vm.stopPrank();

        DisclosureRequest memory request = _disclosure(object, asIs, auditor, auditor);
        request.scopeId = open;
        request.policyVersion = 2;
        vm.prank(auditor);
        bytes32 id = ledger.requestDisclosure(request);
        assertEq(uint8(ledger.disclosureOf(id).status), uint8(DisclosureStatus.AUTHORIZED));
    }

    function test_FrozenAuthorizerGrantsNothingMore() public {
        vm.startPrank(controller);
        authorizer.freeze(scopeId);
        vm.expectRevert(abi.encodeWithSelector(FHEIFGrantAuthorizer.ScopeFrozen.selector, scopeId));
        authorizer.grant(scopeId, _terms(stranger, FHEIF.CAP_RECEIVE_VIEW, 0, auditView));
        // The requirement of approvals can go up and cannot come down.
        authorizer.setRequiredApprovals(scopeId, CLASS_STATE, auditView, 3);
        vm.expectRevert(abi.encodeWithSelector(FHEIFGrantAuthorizer.ScopeFrozen.selector, scopeId));
        authorizer.setRequiredApprovals(scopeId, CLASS_STATE, auditView, 1);
        vm.stopPrank();
    }
}

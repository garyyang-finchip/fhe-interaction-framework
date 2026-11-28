// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.20;

import "./FHEIFBase.sol";

/// The example authorizer: grants, passing on, revocation.
contract FHEIFAuthorizerTest is FHEIFBase {
    function test_OnlyTheControllerGrants() public {
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(FHEIFGrantAuthorizer.NotController.selector, stranger));
        authorizer.grant(scopeId, _terms(stranger, FHEIF.CAP_SUBMIT_INPUT, 0, 0));
    }

    function test_AGrantNamesClassAndResourceOrAny() public {
        vm.startPrank(controller);
        _grant(stranger, FHEIF.CAP_REQUEST_DISCLOSURE, CLASS_STATE, auditView);
        vm.stopPrank();
        assertTrue(authorizer.isAuthorized(scopeId, 1, stranger, FHEIF.CAP_REQUEST_DISCLOSURE, CLASS_STATE, auditView));
        assertFalse(authorizer.isAuthorized(scopeId, 1, stranger, FHEIF.CAP_REQUEST_DISCLOSURE, CLASS_QUOTE, auditView));
        assertFalse(authorizer.isAuthorized(scopeId, 1, stranger, FHEIF.CAP_REQUEST_DISCLOSURE, CLASS_STATE, clientView));
        assertFalse(authorizer.isAuthorized(scopeId, 1, stranger, FHEIF.CAP_RECEIVE_VIEW, CLASS_STATE, auditView));
        // The executor holds "any class, any resource" for execution.
        assertTrue(authorizer.isAuthorized(scopeId, 1, executor, FHEIF.CAP_EXECUTE_OPERATION, CLASS_VIEW, PROGRAM_CLIENT));
    }

    function test_AGrantHoldsInsideItsWindow() public {
        FHEIFGrantAuthorizer.GrantTerms memory terms = _terms(stranger, FHEIF.CAP_SUBMIT_INPUT, 0, 0);
        terms.validAfter = uint64(START + 100);
        terms.validUntil = uint64(START + 200);
        vm.prank(controller);
        bytes32 grantId = authorizer.grant(scopeId, terms);
        assertFalse(authorizer.holds(grantId));
        vm.warp(START + 150);
        assertTrue(authorizer.holds(grantId));
        vm.warp(START + 250);
        assertFalse(authorizer.holds(grantId));
    }

    function test_InvalidTerms() public {
        FHEIFGrantAuthorizer.GrantTerms memory terms = _terms(address(0), FHEIF.CAP_SUBMIT_INPUT, 0, 0);
        vm.prank(controller);
        vm.expectRevert(FHEIFGrantAuthorizer.InvalidTerms.selector);
        authorizer.grant(scopeId, terms);
    }

    function test_PassingOnOnlyNarrower() public {
        FHEIFGrantAuthorizer.GrantTerms memory terms = _terms(auditor, FHEIF.CAP_RECEIVE_VIEW, CLASS_STATE, 0);
        terms.delegable = true;
        terms.validUntil = uint64(block.timestamp + 1 days);
        vm.prank(controller);
        bytes32 parent = authorizer.grant(scopeId, terms);

        vm.startPrank(auditor);
        // Another capability, another class, a longer window: each is refused.
        FHEIFGrantAuthorizer.GrantTerms memory child = _terms(stranger, FHEIF.CAP_REQUEST_DISCLOSURE, CLASS_STATE, 0);
        child.validUntil = terms.validUntil;
        vm.expectRevert(abi.encodeWithSelector(FHEIFGrantAuthorizer.NotNarrower.selector, parent));
        authorizer.delegate(parent, child);
        child = _terms(stranger, FHEIF.CAP_RECEIVE_VIEW, CLASS_QUOTE, 0);
        child.validUntil = terms.validUntil;
        vm.expectRevert(abi.encodeWithSelector(FHEIFGrantAuthorizer.NotNarrower.selector, parent));
        authorizer.delegate(parent, child);
        child = _terms(stranger, FHEIF.CAP_RECEIVE_VIEW, CLASS_STATE, auditView);
        vm.expectRevert(abi.encodeWithSelector(FHEIFGrantAuthorizer.NotNarrower.selector, parent));
        authorizer.delegate(parent, child);
        // "Any class" under a named class is wider, and is refused.
        child = _terms(stranger, FHEIF.CAP_RECEIVE_VIEW, 0, auditView);
        child.validUntil = terms.validUntil;
        vm.expectRevert(abi.encodeWithSelector(FHEIFGrantAuthorizer.NotNarrower.selector, parent));
        authorizer.delegate(parent, child);
        // The same class, one named view, a shorter window: narrower.
        child = _terms(stranger, FHEIF.CAP_RECEIVE_VIEW, CLASS_STATE, auditView);
        child.validUntil = uint64(block.timestamp + 1 hours);
        bytes32 passed = authorizer.delegate(parent, child);
        vm.stopPrank();

        assertTrue(authorizer.isAuthorized(scopeId, 1, stranger, FHEIF.CAP_RECEIVE_VIEW, CLASS_STATE, auditView));
        assertFalse(authorizer.isAuthorized(scopeId, 1, stranger, FHEIF.CAP_RECEIVE_VIEW, CLASS_STATE, clientView));
        assertEq(authorizer.grantOf(passed).parent, parent);
    }

    function test_OnlyADelegableGrantIsPassedOnAndOnlyByItsSubject() public {
        vm.prank(controller);
        bytes32 fixedGrant = _grant(auditor, FHEIF.CAP_RECEIVE_VIEW, CLASS_STATE, 0);
        FHEIFGrantAuthorizer.GrantTerms memory child = _terms(stranger, FHEIF.CAP_RECEIVE_VIEW, CLASS_STATE, 0);
        vm.prank(auditor);
        vm.expectRevert(abi.encodeWithSelector(FHEIFGrantAuthorizer.NotDelegable.selector, fixedGrant));
        authorizer.delegate(fixedGrant, child);

        FHEIFGrantAuthorizer.GrantTerms memory terms = _terms(auditor, FHEIF.CAP_RECEIVE_VIEW, CLASS_STATE, 0);
        terms.delegable = true;
        vm.prank(controller);
        bytes32 parent = authorizer.grant(scopeId, terms);
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(FHEIFGrantAuthorizer.NotDelegable.selector, parent));
        authorizer.delegate(parent, child);
    }

    function test_RevokingAGrantEndsWhatWasPassedOnFromIt() public {
        FHEIFGrantAuthorizer.GrantTerms memory terms = _terms(auditor, FHEIF.CAP_RECEIVE_VIEW, CLASS_STATE, 0);
        terms.delegable = true;
        vm.prank(controller);
        bytes32 parent = authorizer.grant(scopeId, terms);
        vm.prank(auditor);
        bytes32 child = authorizer.delegate(parent, _terms(stranger, FHEIF.CAP_RECEIVE_VIEW, CLASS_STATE, 0));
        assertTrue(authorizer.holds(child));
        vm.prank(controller);
        authorizer.revoke(parent);
        assertFalse(authorizer.holds(child));
        assertFalse(authorizer.isAuthorized(scopeId, 1, stranger, FHEIF.CAP_RECEIVE_VIEW, CLASS_STATE, 0));
    }

    function test_RevocationByGrantorOrController() public {
        FHEIFGrantAuthorizer.GrantTerms memory terms = _terms(auditor, FHEIF.CAP_RECEIVE_VIEW, CLASS_STATE, 0);
        terms.delegable = true;
        vm.prank(controller);
        bytes32 parent = authorizer.grant(scopeId, terms);
        vm.prank(auditor);
        bytes32 child = authorizer.delegate(parent, _terms(stranger, FHEIF.CAP_RECEIVE_VIEW, CLASS_STATE, 0));
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(FHEIFGrantAuthorizer.NotGrantor.selector, stranger));
        authorizer.revoke(child);
        vm.prank(auditor);
        authorizer.revoke(child);
        assertFalse(authorizer.holds(child));
        assertTrue(authorizer.holds(parent));
    }

    function test_RequiredApprovalsTakeTheHigherOfClassAndAnyClass() public {
        assertEq(authorizer.requiredApprovals(scopeId, 1, CLASS_STATE, auditView, auditor), 2);
        assertEq(authorizer.requiredApprovals(scopeId, 1, CLASS_QUOTE, auditView, auditor), 0);
        vm.prank(controller);
        authorizer.setRequiredApprovals(scopeId, bytes32(0), auditView, 3);
        assertEq(authorizer.requiredApprovals(scopeId, 1, CLASS_STATE, auditView, auditor), 3);
        assertEq(authorizer.requiredApprovals(scopeId, 1, CLASS_QUOTE, auditView, auditor), 3);
    }

    function test_QualificationIsNotAuthority() public {
        // Holding a share, controlling the key context or executing gives no other capability.
        assertFalse(authorizer.isAuthorized(scopeId, 1, supplierA, FHEIF.CAP_REQUEST_DISCLOSURE, CLASS_STATE, auditView));
        assertFalse(authorizer.isAuthorized(scopeId, 1, keyAdmin, FHEIF.CAP_RECEIVE_VIEW, CLASS_STATE, auditView));
        assertFalse(authorizer.isAuthorized(scopeId, 1, executor, FHEIF.CAP_ACCEPT_RESULT, CLASS_STATE, PROGRAM_BEST));
        assertFalse(authorizer.isAuthorized(scopeId, 1, executor, FHEIF.CAP_RECEIVE_VIEW, CLASS_VIEW, clientView));
    }
}

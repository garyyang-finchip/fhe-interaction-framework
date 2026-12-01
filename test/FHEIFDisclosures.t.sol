// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.20;

import "./FHEIFBase.sol";
import {Vm} from "forge-std/Vm.sol";

contract FHEIFDisclosuresTest is FHEIFBase {
    bytes32 internal state;
    bytes32 internal viewObject;

    function setUp() public override {
        super.setUp();
        state = _state();
        viewObject = _clientViewObject(state);
    }

    function _request(DisclosureRequest memory request) internal returns (bytes32 id) {
        vm.prank(request.requester);
        id = ledger.requestDisclosure(request);
    }

    // The path to release

    function test_ReleaseNeedsEveryHolderOfTheQuorum() public {
        bytes32 id = _request(_disclosure(viewObject, clientView, client, client));
        Disclosure memory disclosure = ledger.disclosureOf(id);
        assertEq(uint8(disclosure.status), uint8(DisclosureStatus.AUTHORIZED));
        assertEq(disclosure.approvalsRequired, 0);

        vm.prank(supplierA);
        ledger.attestRelease(id);
        vm.prank(supplierB);
        ledger.attestRelease(id);
        assertEq(uint8(ledger.disclosureOf(id).status), uint8(DisclosureStatus.AUTHORIZED));
        assertTrue(ledger.hasAttested(id, supplierA));
        assertFalse(ledger.hasAttested(id, client));
        vm.prank(client);
        ledger.attestRelease(id);
        assertEq(uint8(ledger.disclosureOf(id).status), uint8(DisclosureStatus.RELEASED));
        assertEq(ledger.disclosureOf(id).attestations, 3);
    }

    // Holders contribute only once the disclosure is RELEASED: the ledger marks that moment with one
    // event, emitted by the attestation that completes the quorum and by no other.
    function test_ReleasedIsSignalledOnlyByTheAttestationThatCompletesTheQuorum() public {
        bytes32 id = _request(_disclosure(viewObject, clientView, client, client));
        bytes32 released = keccak256("DisclosureReleased(bytes32)");
        address[3] memory holders = [supplierA, supplierB, client];
        for (uint256 i = 0; i < holders.length; i++) {
            vm.recordLogs();
            vm.prank(holders[i]);
            ledger.attestRelease(id);
            Vm.Log[] memory logs = vm.getRecordedLogs();
            bool signalled = false;
            for (uint256 j = 0; j < logs.length; j++) {
                if (logs[j].topics[0] == released) {
                    assertEq(logs[j].topics[1], id);
                    signalled = true;
                }
            }
            assertEq(signalled, i == holders.length - 1);
            assertEq(
                uint8(ledger.disclosureOf(id).status),
                uint8(i == holders.length - 1 ? DisclosureStatus.RELEASED : DisclosureStatus.AUTHORIZED)
            );
        }
    }

    function test_OnlyHoldersOfTheEpochAttest() public {
        bytes32 id = _request(_disclosure(viewObject, clientView, client, client));
        vm.prank(executor);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.NotKeyHolder.selector, executor));
        ledger.attestRelease(id);
        // Controlling the scope or the key context is not holding a share.
        vm.prank(controller);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.NotKeyHolder.selector, controller));
        ledger.attestRelease(id);
        vm.prank(keyAdmin);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.NotKeyHolder.selector, keyAdmin));
        ledger.attestRelease(id);
    }

    function test_AHolderAttestsOnce() public {
        bytes32 id = _request(_disclosure(viewObject, clientView, client, client));
        vm.prank(supplierA);
        ledger.attestRelease(id);
        vm.prank(supplierA);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.AlreadyRecorded.selector, supplierA));
        ledger.attestRelease(id);
    }

    function test_ReleasedIsFinal() public {
        bytes32 id = _request(_disclosure(viewObject, clientView, client, client));
        _attestAll(id);
        vm.prank(controller);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.InvalidState.selector, id));
        ledger.refuseDisclosure(id, bytes32("late"));
        vm.warp(block.timestamp + 2 hours);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.InvalidState.selector, id));
        ledger.expireDisclosure(id);
        assertEq(uint8(ledger.disclosureOf(id).status), uint8(DisclosureStatus.RELEASED));
    }

    function test_TheSameViewGoesToDifferentAudiences() public {
        bytes32 publicObject = _run(PROGRAM_PUBLIC, publicView, CLASS_VIEW, _one(state), keccak256("public-view"));
        bytes32 id = _request(_disclosure(publicObject, publicView, FHEIF.AUDIENCE_PUBLIC, client));
        _attestAll(id);
        assertEq(uint8(ledger.disclosureOf(id).status), uint8(DisclosureStatus.RELEASED));
        // The public may not receive the client view, although both rest on the same state.
        DisclosureRequest memory request = _disclosure(viewObject, clientView, FHEIF.AUDIENCE_PUBLIC, client);
        vm.prank(client);
        vm.expectRevert(
            abi.encodeWithSelector(IFHEIFLedger.NotAuthorized.selector, FHEIF.AUDIENCE_PUBLIC, FHEIF.CAP_RECEIVE_VIEW)
        );
        ledger.requestDisclosure(request);
    }

    // What a view lets through

    function test_AnObjectIsReleasedOnlyUnderTheViewItWasComputedFor() public {
        DisclosureRequest memory request = _disclosure(viewObject, publicView, FHEIF.AUDIENCE_PUBLIC, client);
        vm.prank(client);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.ViewMismatch.selector, publicView));
        ledger.requestDisclosure(request);
    }

    function test_StateIsNotReleasedUnderAComputedView() public {
        // The state holds more than the client view: asking for it under that view is refused.
        DisclosureRequest memory request = _disclosure(state, clientView, client, client);
        vm.prank(client);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.ViewMismatch.selector, clientView));
        ledger.requestDisclosure(request);
    }

    function test_IdentityViewIsBoundToItsClasses() public {
        bytes32 quote = _input(supplierA, CLASS_QUOTE, keccak256("another-quote"));
        DisclosureRequest memory request = _disclosure(quote, auditView, auditor, auditor);
        vm.prank(auditor);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.InputOutOfRange.selector, quote, auditView));
        ledger.requestDisclosure(request);
    }

    function test_NobodyHoldsTheIdentityViewByRank() public {
        // The controller of the scope and the key controller have no grant for it, so they get nothing.
        DisclosureRequest memory request = _disclosure(state, auditView, controller, controller);
        vm.prank(controller);
        vm.expectRevert(
            abi.encodeWithSelector(IFHEIFLedger.NotAuthorized.selector, controller, FHEIF.CAP_REQUEST_DISCLOSURE)
        );
        ledger.requestDisclosure(request);
        request = _disclosure(state, auditView, keyAdmin, auditor);
        vm.prank(auditor);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.NotAuthorized.selector, keyAdmin, FHEIF.CAP_RECEIVE_VIEW));
        ledger.requestDisclosure(request);
    }

    // Approvals

    function test_AuditReleaseWaitsForItsApprovals() public {
        bytes32 id = _request(_disclosure(state, auditView, auditor, auditor));
        Disclosure memory disclosure = ledger.disclosureOf(id);
        assertEq(uint8(disclosure.status), uint8(DisclosureStatus.REQUESTED));
        assertEq(disclosure.approvalsRequired, 2);
        vm.prank(supplierA);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.InvalidState.selector, id));
        ledger.attestRelease(id);

        vm.prank(controller);
        ledger.approveDisclosure(id);
        assertEq(uint8(ledger.disclosureOf(id).status), uint8(DisclosureStatus.REQUESTED));
        vm.prank(controller);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.AlreadyRecorded.selector, controller));
        ledger.approveDisclosure(id);
        vm.prank(auditor);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.NotAuthorized.selector, auditor, FHEIF.CAP_APPROVE_DISCLOSURE));
        ledger.approveDisclosure(id);
        vm.prank(client);
        ledger.approveDisclosure(id);
        assertEq(uint8(ledger.disclosureOf(id).status), uint8(DisclosureStatus.AUTHORIZED));
        _attestAll(id);
        assertEq(uint8(ledger.disclosureOf(id).status), uint8(DisclosureStatus.RELEASED));
    }

    function test_ApprovingIsNotHoldingAShare() public {
        bytes32 id = _request(_disclosure(state, auditView, auditor, auditor));
        vm.prank(controller);
        ledger.approveDisclosure(id);
        vm.prank(client);
        ledger.approveDisclosure(id);
        // The controller approved and still cannot release.
        vm.prank(controller);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.NotKeyHolder.selector, controller));
        ledger.attestRelease(id);
        // Supplier A holds a share and could not approve.
        assertFalse(ledger.hasApproved(id, supplierA));
    }

    function test_AnApproverRefuses() public {
        bytes32 id = _request(_disclosure(state, auditView, auditor, auditor));
        vm.prank(client);
        ledger.refuseDisclosure(id, bytes32("not-now"));
        assertEq(uint8(ledger.disclosureOf(id).status), uint8(DisclosureStatus.REFUSED));
        vm.prank(controller);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.InvalidState.selector, id));
        ledger.approveDisclosure(id);
    }

    // The request is bound to its context

    function test_DisclosureOnlyByItsRequester() public {
        DisclosureRequest memory request = _disclosure(viewObject, clientView, client, client);
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.NotRequester.selector, stranger));
        ledger.requestDisclosure(request);
    }

    function test_DisclosureCannotBeReplayed() public {
        DisclosureRequest memory request = _disclosure(viewObject, clientView, client, client);
        bytes32 id = _request(request);
        _attestAll(id);
        vm.prank(client);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.RequestAlreadyUsed.selector, id));
        ledger.requestDisclosure(request);
    }

    function test_DisclosureRefusesWrongScope() public {
        vm.startPrank(stranger);
        bytes32 second = registry.createScope(
            bytes32("second"),
            keccak256("d"),
            "",
            FHEIF.RECORD_OPEN,
            PolicyInit(keccak256("p"), address(authorizer), SuccessorRight.NARROW_ONLY)
        );
        registry.admitKeyContext(second, keyContextId);
        bytes32 foreignView =
            registry.defineView(second, FHEIF.PROGRAM_IDENTITY, keccak256("as-is"), keyContextId, new bytes32[](0));
        authorizer.grant(second, _terms(stranger, FHEIF.CAP_REQUEST_DISCLOSURE, 0, 0));
        authorizer.grant(second, _terms(stranger, FHEIF.CAP_RECEIVE_VIEW, 0, 0));
        vm.stopPrank();
        // A scope whose controller grants itself everything still cannot reach an object of another scope.
        DisclosureRequest memory request = _disclosure(state, foreignView, stranger, stranger);
        request.scopeId = second;
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.ObjectScopeMismatch.selector, state));
        ledger.requestDisclosure(request);
        // Nor can a view of that scope be used for an object here.
        request = _disclosure(state, foreignView, auditor, auditor);
        vm.prank(auditor);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.ViewMismatch.selector, foreignView));
        ledger.requestDisclosure(request);
    }

    function test_DisclosureRefusesWrongKeyContextOrEpoch() public {
        DisclosureRequest memory request = _disclosure(viewObject, clientView, client, client);
        request.keyEpoch = 2;
        vm.prank(client);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.KeyContextMismatch.selector, viewObject));
        ledger.requestDisclosure(request);
        request.keyEpoch = 1;
        request.keyContextId = bytes32("other");
        vm.prank(client);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.KeyContextMismatch.selector, viewObject));
        ledger.requestDisclosure(request);
    }

    function test_DisclosureNamesTheCurrentPolicyVersion() public {
        DisclosureRequest memory request = _disclosure(viewObject, clientView, client, client);
        request.policyVersion = 7;
        vm.prank(client);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.PolicyVersionMismatch.selector, uint64(7), uint64(1)));
        ledger.requestDisclosure(request);
    }

    function test_DisclosureWindowIsChecked() public {
        DisclosureRequest memory request = _disclosure(viewObject, clientView, client, client);
        request.validAfter = request.validUntil + 1;
        vm.prank(client);
        vm.expectRevert(IFHEIFLedger.InvalidRequest.selector);
        ledger.requestDisclosure(request);
        request = _disclosure(viewObject, clientView, client, client);
        vm.warp(block.timestamp + 2 hours);
        vm.prank(client);
        vm.expectRevert();
        ledger.requestDisclosure(request);
    }

    function test_ReleaseWaitsForValidAfter() public {
        DisclosureRequest memory request = _disclosure(viewObject, clientView, client, client);
        request.validAfter = uint64(block.timestamp + 10 minutes);
        bytes32 id = _request(request);
        (bool releasable, bytes32 reason) = ledger.isReleasable(id);
        assertFalse(releasable);
        assertEq(reason, FHEIF.REASON_NOT_YET_VALID);
        vm.prank(supplierA);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.NotReleasable.selector, id, FHEIF.REASON_NOT_YET_VALID));
        ledger.attestRelease(id);
        vm.warp(block.timestamp + 11 minutes);
        _attestAll(id);
        assertEq(uint8(ledger.disclosureOf(id).status), uint8(DisclosureStatus.RELEASED));
    }

    function test_CommittedScopeRecordsNoOpenDisclosure() public {
        vm.startPrank(stranger);
        bytes32 quiet = registry.createScope(
            bytes32("quiet"),
            keccak256("d"),
            "",
            FHEIF.RECORD_COMMITTED,
            PolicyInit(keccak256("p"), address(authorizer), SuccessorRight.NARROW_ONLY)
        );
        registry.admitKeyContext(quiet, keyContextId);
        bytes32 quietView =
            registry.defineView(quiet, FHEIF.PROGRAM_IDENTITY, keccak256("as-is"), keyContextId, new bytes32[](0));
        authorizer.grant(quiet, _terms(stranger, FHEIF.CAP_SUBMIT_INPUT, 0, 0));
        authorizer.grant(quiet, _terms(stranger, FHEIF.CAP_REQUEST_DISCLOSURE, 0, 0));
        authorizer.grant(quiet, _terms(stranger, FHEIF.CAP_RECEIVE_VIEW, 0, 0));
        bytes32 object = ledger.submitInput(InputSubmission(quiet, keyContextId, 1, CLASS_QUOTE, keccak256("q"), ""));
        DisclosureRequest memory request = _disclosure(object, quietView, stranger, stranger);
        request.scopeId = quiet;
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.RecordModeMismatch.selector, quiet));
        ledger.requestDisclosure(request);
        vm.stopPrank();
    }

    // Authority is checked again when the release happens

    function test_RevocationBeforeReleaseStopsTheRelease() public {
        vm.prank(controller);
        bytes32 grantId = _grant(supplierB, FHEIF.CAP_RECEIVE_VIEW, 0, clientView);
        vm.prank(controller);
        _grant(supplierB, FHEIF.CAP_REQUEST_DISCLOSURE, 0, clientView);
        bytes32 id = _request(_disclosure(viewObject, clientView, supplierB, supplierB));
        vm.prank(supplierA);
        ledger.attestRelease(id);

        vm.prank(controller);
        authorizer.revoke(grantId);
        (bool releasable, bytes32 reason) = ledger.isReleasable(id);
        assertFalse(releasable);
        assertEq(reason, FHEIF.REASON_NOT_AUTHORIZED);
        vm.prank(client);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.NotReleasable.selector, id, FHEIF.REASON_NOT_AUTHORIZED));
        ledger.attestRelease(id);

        // Anybody can then close the request, and it never becomes released.
        vm.prank(stranger);
        ledger.refuseDisclosure(id, bytes32(0));
        assertEq(uint8(ledger.disclosureOf(id).status), uint8(DisclosureStatus.REFUSED));
        assertEq(ledger.disclosureOf(id).attestations, 1);
    }

    function test_ExpiryBeforeReleaseStopsTheRelease() public {
        bytes32 id = _request(_disclosure(viewObject, clientView, client, client));
        vm.prank(supplierA);
        ledger.attestRelease(id);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.NotExpired.selector, id));
        ledger.expireDisclosure(id);
        vm.warp(block.timestamp + 2 hours);
        vm.prank(supplierB);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.NotReleasable.selector, id, FHEIF.REASON_EXPIRED));
        ledger.attestRelease(id);
        ledger.expireDisclosure(id);
        assertEq(uint8(ledger.disclosureOf(id).status), uint8(DisclosureStatus.EXPIRED));
    }

    function test_PauseHoldsAReleaseAndResumeLetsItFinish() public {
        bytes32 id = _request(_disclosure(viewObject, clientView, client, client));
        vm.prank(controller);
        registry.pauseScope(scopeId);
        vm.prank(supplierA);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.NotReleasable.selector, id, FHEIF.REASON_SCOPE_PAUSED));
        ledger.attestRelease(id);
        // A pause is not a reason to close the request.
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.StillReleasable.selector, id));
        ledger.refuseDisclosure(id, bytes32(0));
        vm.prank(controller);
        registry.resumeScope(scopeId);
        _attestAll(id);
        assertEq(uint8(ledger.disclosureOf(id).status), uint8(DisclosureStatus.RELEASED));
    }

    function test_ClosingTheScopeEndsReleases() public {
        bytes32 id = _request(_disclosure(viewObject, clientView, client, client));
        vm.prank(controller);
        registry.closeScope(scopeId);
        vm.prank(supplierA);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.NotReleasable.selector, id, FHEIF.REASON_SCOPE_CLOSED));
        ledger.attestRelease(id);
        vm.prank(stranger);
        ledger.refuseDisclosure(id, bytes32(0));
        assertEq(uint8(ledger.disclosureOf(id).status), uint8(DisclosureStatus.REFUSED));
    }

    function test_PolicyUpdateStrandsAReleaseInFlight() public {
        bytes32 id = _request(_disclosure(viewObject, clientView, client, client));
        vm.prank(controller);
        registry.updatePolicy(scopeId, PolicyInit(keccak256("policy-2"), address(authorizer), SuccessorRight.NARROW_ONLY));
        vm.prank(supplierA);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.NotReleasable.selector, id, FHEIF.REASON_POLICY_SUPERSEDED));
        ledger.attestRelease(id);
        vm.prank(stranger);
        ledger.refuseDisclosure(id, bytes32(0));
        // The same release can be asked for again under the new version.
        bytes32 again = _request(_disclosure(viewObject, clientView, client, client));
        _attestAll(again);
        assertEq(uint8(ledger.disclosureOf(again).status), uint8(DisclosureStatus.RELEASED));
    }

    function test_RetiredViewEndsReleases() public {
        bytes32 id = _request(_disclosure(viewObject, clientView, client, client));
        vm.prank(controller);
        registry.retireView(clientView);
        vm.prank(supplierA);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.NotReleasable.selector, id, FHEIF.REASON_VIEW_RETIRED));
        ledger.attestRelease(id);
    }

    // Key epochs

    function test_RetiredEpochStillReleasesItsObjectsThroughItsOwnHolders() public {
        EpochInit memory init = _epoch(2);
        init.holders[1] = auditor;
        vm.prank(keyAdmin);
        registry.openEpoch(keyContextId, init, CarryOver.RETAIN);

        bytes32 id = _request(_disclosure(viewObject, clientView, client, client));
        // The object stays under epoch 1: a holder of epoch 2 only cannot contribute.
        vm.prank(auditor);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.NotKeyHolder.selector, auditor));
        ledger.attestRelease(id);
        // Supplier B is no holder of epoch 2 and remains one of epoch 1.
        _attestAll(id);
        assertEq(uint8(ledger.disclosureOf(id).status), uint8(DisclosureStatus.RELEASED));
    }

    function test_RevokedEpochReleasesNothing() public {
        bytes32 id = _request(_disclosure(viewObject, clientView, client, client));
        vm.prank(keyAdmin);
        registry.revokeEpoch(keyContextId, 1);
        vm.prank(supplierA);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.NotReleasable.selector, id, FHEIF.REASON_EPOCH_NOT_USABLE));
        ledger.attestRelease(id);
        DisclosureRequest memory request = _disclosure(viewObject, clientView, client, client);
        vm.prank(client);
        vm.expectRevert(
            abi.encodeWithSelector(IFHEIFLedger.EpochNotUsable.selector, keyContextId, uint32(1), EpochStatus.REVOKED)
        );
        ledger.requestDisclosure(request);
    }

    function test_IsReleasableOnlyForAuthorized() public {
        bytes32 id = _request(_disclosure(state, auditView, auditor, auditor));
        (bool releasable,) = ledger.isReleasable(id);
        assertFalse(releasable);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.UnknownSubject.selector, bytes32("x")));
        ledger.isReleasable(bytes32("x"));
    }
}

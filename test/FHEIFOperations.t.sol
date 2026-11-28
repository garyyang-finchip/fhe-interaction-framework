// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.20;

import "./FHEIFBase.sol";

contract FHEIFOperationsTest is FHEIFBase {
    // Inputs

    function test_InputIsAcceptedAndBound() public {
        bytes32 id = _input(supplierA, CLASS_QUOTE, keccak256("quote-a"));
        ProtectedObject memory object = ledger.objectOf(id);
        assertEq(uint8(object.status), uint8(ObjectStatus.ACCEPTED));
        assertEq(uint8(object.origin), uint8(ObjectOrigin.INPUT));
        assertEq(object.scopeId, scopeId);
        assertEq(object.keyContextId, keyContextId);
        assertEq(object.keyEpoch, 1);
        assertEq(object.policyVersion, 1);
        assertEq(object.classId, CLASS_QUOTE);
        assertEq(object.viewId, bytes32(0));
        assertEq(object.submitter, supplierA);
    }

    function test_InputNeedsCapabilityForItsClass() public {
        vm.prank(supplierA);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.NotAuthorized.selector, supplierA, FHEIF.CAP_SUBMIT_INPUT));
        ledger.submitInput(InputSubmission(scopeId, keyContextId, 1, CLASS_CAP, keccak256("x"), ""));
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.NotAuthorized.selector, stranger, FHEIF.CAP_SUBMIT_INPUT));
        ledger.submitInput(InputSubmission(scopeId, keyContextId, 1, CLASS_QUOTE, keccak256("x"), ""));
    }

    function test_SameInputCannotBeSubmittedTwice() public {
        bytes32 id = _input(supplierA, CLASS_QUOTE, keccak256("quote-a"));
        vm.prank(supplierA);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.ObjectExists.selector, id));
        ledger.submitInput(InputSubmission(scopeId, keyContextId, 1, CLASS_QUOTE, keccak256("quote-a"), ""));
        // The same commitment from another submitter is another object.
        bytes32 other = _input(supplierB, CLASS_QUOTE, keccak256("quote-a"));
        assertTrue(other != id);
    }

    function test_InputNeedsActiveScope() public {
        vm.prank(controller);
        registry.pauseScope(scopeId);
        vm.prank(supplierA);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.ScopeNotActive.selector, scopeId, ScopeStatus.PAUSED));
        ledger.submitInput(InputSubmission(scopeId, keyContextId, 1, CLASS_QUOTE, keccak256("x"), ""));
    }

    function test_InputNeedsAdmittedKeyContextAndActiveEpoch() public {
        bytes32 other = registry.createKeyContext(bytes32("other"), profileId, keccak256("d"), "", _epoch(7));
        vm.prank(supplierA);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.KeyContextNotAdmitted.selector, scopeId, other));
        ledger.submitInput(InputSubmission(scopeId, other, 1, CLASS_QUOTE, keccak256("x"), ""));

        vm.prank(keyAdmin);
        registry.openEpoch(keyContextId, _epoch(2), CarryOver.RETAIN);
        vm.prank(supplierA);
        vm.expectRevert(
            abi.encodeWithSelector(IFHEIFLedger.EpochNotUsable.selector, keyContextId, uint32(1), EpochStatus.RETIRED)
        );
        ledger.submitInput(InputSubmission(scopeId, keyContextId, 1, CLASS_QUOTE, keccak256("x"), ""));
        vm.prank(supplierA);
        ledger.submitInput(InputSubmission(scopeId, keyContextId, 2, CLASS_QUOTE, keccak256("x"), ""));
    }

    // Operations: the path to acceptance

    function test_OperationLifecycle() public {
        bytes32 quoteA = _input(supplierA, CLASS_QUOTE, keccak256("quote-a"));
        bytes32 quoteB = _input(supplierB, CLASS_QUOTE, keccak256("quote-b"));
        OperationRequest memory request = _operation(PROGRAM_BEST, bytes32(0), CLASS_STATE, _two(quoteA, quoteB));

        vm.prank(client);
        bytes32 operationId = ledger.requestOperation(request);
        assertEq(operationId, ledger.hashOperationRequest(request));
        assertEq(uint8(ledger.operationOf(operationId).status), uint8(OperationStatus.ADMITTED));

        vm.prank(executor);
        bytes32 outputId = ledger.submitResult(operationId, _outputs(keccak256("state")))[0];
        assertEq(uint8(ledger.operationOf(operationId).status), uint8(OperationStatus.RESULT_SUBMITTED));
        assertEq(uint8(ledger.objectOf(outputId).status), uint8(ObjectStatus.PROPOSED));

        vm.prank(client);
        ledger.acceptResult(operationId);
        Operation memory operation = ledger.operationOf(operationId);
        assertEq(uint8(operation.status), uint8(OperationStatus.ACCEPTED));
        assertEq(operation.submittedBy, executor);
        assertEq(operation.outputs.length, 1);
        ProtectedObject memory output = ledger.objectOf(outputId);
        assertEq(uint8(output.status), uint8(ObjectStatus.ACCEPTED));
        assertEq(uint8(output.origin), uint8(ObjectOrigin.OUTPUT));
        assertEq(output.originId, operationId);
        assertEq(output.policyVersion, 1);
        assertEq(output.classId, CLASS_STATE);
    }

    function test_AcceptedOutputFeedsTheNextOperationWithoutDisclosure() public {
        bytes32 state = _state();
        bytes32 viewObject = _clientViewObject(state);
        ProtectedObject memory object = ledger.objectOf(viewObject);
        assertEq(object.viewId, clientView);
        assertEq(uint8(object.status), uint8(ObjectStatus.ACCEPTED));
        // No disclosure was requested anywhere on the way.
        assertEq(ledger.evidenceCount(state), 0);
    }

    function test_ProposedOutputIsNotUsable() public {
        bytes32 quoteA = _input(supplierA, CLASS_QUOTE, keccak256("quote-a"));
        OperationRequest memory request = _operation(PROGRAM_BEST, bytes32(0), CLASS_STATE, _one(quoteA));
        vm.prank(client);
        bytes32 operationId = ledger.requestOperation(request);
        vm.prank(executor);
        bytes32 proposed = ledger.submitResult(operationId, _outputs(keccak256("state")))[0];

        OperationRequest memory next = _operation(PROGRAM_CLIENT, clientView, CLASS_VIEW, _one(proposed));
        vm.prank(client);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.ObjectNotAccepted.selector, proposed));
        ledger.requestOperation(next);

        DisclosureRequest memory disclosure = _disclosure(proposed, auditView, auditor, auditor);
        vm.prank(auditor);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.ObjectNotAccepted.selector, proposed));
        ledger.requestDisclosure(disclosure);
    }

    function test_RejectedOutputIsNotUsable() public {
        bytes32 quoteA = _input(supplierA, CLASS_QUOTE, keccak256("quote-a"));
        OperationRequest memory request = _operation(PROGRAM_BEST, bytes32(0), CLASS_STATE, _one(quoteA));
        vm.prank(client);
        bytes32 operationId = ledger.requestOperation(request);
        vm.prank(executor);
        bytes32 output = ledger.submitResult(operationId, _outputs(keccak256("state")))[0];
        vm.prank(client);
        ledger.rejectResult(operationId, FHEIF.REASON_UNDETERMINABLE);
        assertEq(uint8(ledger.operationOf(operationId).status), uint8(OperationStatus.REJECTED));
        assertEq(uint8(ledger.objectOf(output).status), uint8(ObjectStatus.REJECTED));
        vm.prank(client);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.InvalidState.selector, operationId));
        ledger.acceptResult(operationId);
    }

    // Operations: admission is refused

    function test_OperationOnlyByItsRequester() public {
        bytes32 quoteA = _input(supplierA, CLASS_QUOTE, keccak256("quote-a"));
        OperationRequest memory request = _operation(PROGRAM_BEST, bytes32(0), CLASS_STATE, _one(quoteA));
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.NotRequester.selector, stranger));
        ledger.requestOperation(request);
    }

    function test_OperationRequesterNeedsCapabilityOverEveryInput() public {
        bytes32 quoteA = _input(supplierA, CLASS_QUOTE, keccak256("quote-a"));
        OperationRequest memory request = _operation(PROGRAM_BEST, bytes32(0), CLASS_STATE, _one(quoteA));
        request.requester = supplierA;
        vm.prank(supplierA);
        vm.expectRevert(
            abi.encodeWithSelector(IFHEIFLedger.NotAuthorized.selector, supplierA, FHEIF.CAP_REQUEST_OPERATION)
        );
        ledger.requestOperation(request);
    }

    function test_OperationCannotBeReplayed() public {
        bytes32 quoteA = _input(supplierA, CLASS_QUOTE, keccak256("quote-a"));
        OperationRequest memory request = _operation(PROGRAM_BEST, bytes32(0), CLASS_STATE, _one(quoteA));
        vm.prank(client);
        bytes32 operationId = ledger.requestOperation(request);
        vm.prank(client);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.RequestAlreadyUsed.selector, operationId));
        ledger.requestOperation(request);
    }

    function test_OperationNamesTheCurrentPolicyVersion() public {
        bytes32 quoteA = _input(supplierA, CLASS_QUOTE, keccak256("quote-a"));
        OperationRequest memory request = _operation(PROGRAM_BEST, bytes32(0), CLASS_STATE, _one(quoteA));
        request.policyVersion = 2;
        vm.prank(client);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.PolicyVersionMismatch.selector, uint64(2), uint64(1)));
        ledger.requestOperation(request);
    }

    function test_OperationPastItsValidity() public {
        bytes32 quoteA = _input(supplierA, CLASS_QUOTE, keccak256("quote-a"));
        OperationRequest memory request = _operation(PROGRAM_BEST, bytes32(0), CLASS_STATE, _one(quoteA));
        vm.warp(block.timestamp + 2 hours);
        vm.prank(client);
        vm.expectRevert();
        ledger.requestOperation(request);
    }

    function test_OperationNeedsInputs() public {
        OperationRequest memory request = _operation(PROGRAM_BEST, bytes32(0), CLASS_STATE, new bytes32[](0));
        vm.prank(client);
        vm.expectRevert(IFHEIFLedger.InvalidRequest.selector);
        ledger.requestOperation(request);
    }

    function test_OperationRefusesObjectOfAnotherScope() public {
        // A second scope with its own input, under the same key context.
        vm.startPrank(stranger);
        bytes32 second = registry.createScope(
            bytes32("second"),
            keccak256("d"),
            "",
            FHEIF.RECORD_OPEN,
            PolicyInit(keccak256("p"), address(authorizer), SuccessorRight.NARROW_ONLY)
        );
        registry.admitKeyContext(second, keyContextId);
        authorizer.grant(second, _terms(stranger, FHEIF.CAP_SUBMIT_INPUT, 0, 0));
        bytes32 foreign = ledger.submitInput(InputSubmission(second, keyContextId, 1, CLASS_QUOTE, keccak256("f"), ""));
        vm.stopPrank();

        OperationRequest memory request = _operation(PROGRAM_BEST, bytes32(0), CLASS_STATE, _one(foreign));
        vm.prank(client);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.ObjectScopeMismatch.selector, foreign));
        ledger.requestOperation(request);
    }

    function test_OperationRefusesObjectOfAnotherKeyContext() public {
        bytes32 other = registry.createKeyContext(bytes32("other"), profileId, keccak256("d"), "", _epoch(7));
        vm.prank(controller);
        registry.admitKeyContext(scopeId, other);
        vm.prank(supplierA);
        bytes32 elsewhere = ledger.submitInput(InputSubmission(scopeId, other, 1, CLASS_QUOTE, keccak256("e"), ""));
        OperationRequest memory request = _operation(PROGRAM_BEST, bytes32(0), CLASS_STATE, _one(elsewhere));
        vm.prank(client);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.KeyContextMismatch.selector, elsewhere));
        ledger.requestOperation(request);
    }

    function test_OperationRefusesInputsOfDifferentEpochs() public {
        bytes32 old = _input(supplierA, CLASS_QUOTE, keccak256("old"));
        vm.prank(keyAdmin);
        registry.openEpoch(keyContextId, _epoch(2), CarryOver.RETAIN);
        OperationRequest memory request = _operation(PROGRAM_BEST, bytes32(0), CLASS_STATE, _one(old));
        // Named under the retired epoch: nothing new is produced under it.
        vm.prank(client);
        vm.expectRevert(
            abi.encodeWithSelector(IFHEIFLedger.EpochNotUsable.selector, keyContextId, uint32(1), EpochStatus.RETIRED)
        );
        ledger.requestOperation(request);
        // Named across epochs: only a declared conversion may do that.
        request.outputEpoch = 2;
        vm.prank(client);
        vm.expectRevert(
            abi.encodeWithSelector(IFHEIFLedger.ConversionNotDeclared.selector, keyContextId, uint32(1), uint32(2))
        );
        ledger.requestOperation(request);
        // Named under the new epoch with an input of the old one.
        request.inputEpoch = 2;
        vm.prank(client);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.KeyContextMismatch.selector, old));
        ledger.requestOperation(request);
    }

    function test_DeclaredConversionMovesAnObjectToTheNewEpoch() public {
        bytes32 old = _input(supplierA, CLASS_QUOTE, keccak256("old"));
        vm.prank(keyAdmin);
        registry.openEpoch(keyContextId, _epoch(2), CarryOver.CONVERT);
        OperationRequest memory request = _operation(keccak256("example.program.rekey"), bytes32(0), CLASS_QUOTE, _one(old));
        request.outputEpoch = 2;
        vm.prank(client);
        bytes32 operationId = ledger.requestOperation(request);
        vm.prank(executor);
        bytes32 moved = ledger.submitResult(operationId, _outputs(keccak256("moved")))[0];
        vm.prank(client);
        ledger.acceptResult(operationId);
        assertEq(ledger.objectOf(moved).keyEpoch, 2);
        assertEq(ledger.objectOf(old).keyEpoch, 1);
    }

    function test_ViewOperationChecksProgramAndInputRange() public {
        bytes32 state = _state();
        // Wrong program for the view.
        OperationRequest memory request = _operation(PROGRAM_PUBLIC, clientView, CLASS_VIEW, _one(state));
        vm.prank(client);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.ViewMismatch.selector, clientView));
        ledger.requestOperation(request);
        // An input outside the range the view was defined over.
        bytes32 rawQuote = _input(supplierA, CLASS_QUOTE, keccak256("raw"));
        request = _operation(PROGRAM_CLIENT, clientView, CLASS_VIEW, _one(rawQuote));
        vm.prank(client);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.InputOutOfRange.selector, rawQuote, clientView));
        ledger.requestOperation(request);
        // A retired view produces nothing more.
        vm.prank(controller);
        registry.retireView(clientView);
        request = _operation(PROGRAM_CLIENT, clientView, CLASS_VIEW, _one(state));
        vm.prank(client);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.ViewMismatch.selector, clientView));
        ledger.requestOperation(request);
    }

    // Operations: execution and acceptance

    function test_OnlyTheDesignatedExecutorSubmits() public {
        bytes32 quoteA = _input(supplierA, CLASS_QUOTE, keccak256("quote-a"));
        OperationRequest memory request = _operation(PROGRAM_BEST, bytes32(0), CLASS_STATE, _one(quoteA));
        vm.prank(client);
        bytes32 operationId = ledger.requestOperation(request);
        vm.prank(controller);
        _grant(stranger, FHEIF.CAP_EXECUTE_OPERATION, 0, 0);
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.NotDesignatedExecutor.selector, stranger));
        ledger.submitResult(operationId, _outputs(keccak256("state")));
    }

    function test_AnOpenRequestIsExecutedByAnyAuthorizedExecutor() public {
        bytes32 quoteA = _input(supplierA, CLASS_QUOTE, keccak256("quote-a"));
        OperationRequest memory request = _operation(PROGRAM_BEST, bytes32(0), CLASS_STATE, _one(quoteA));
        request.executor = address(0);
        vm.prank(client);
        bytes32 operationId = ledger.requestOperation(request);
        vm.prank(stranger);
        vm.expectRevert(
            abi.encodeWithSelector(IFHEIFLedger.NotAuthorized.selector, stranger, FHEIF.CAP_EXECUTE_OPERATION)
        );
        ledger.submitResult(operationId, _outputs(keccak256("state")));
        vm.prank(executor);
        ledger.submitResult(operationId, _outputs(keccak256("state")));
    }

    function test_AcceptanceNeedsItsOwnCapability() public {
        bytes32 quoteA = _input(supplierA, CLASS_QUOTE, keccak256("quote-a"));
        OperationRequest memory request = _operation(PROGRAM_BEST, bytes32(0), CLASS_STATE, _one(quoteA));
        vm.prank(client);
        bytes32 operationId = ledger.requestOperation(request);
        vm.prank(executor);
        ledger.submitResult(operationId, _outputs(keccak256("state")));
        // The executor computed the result and cannot make it the state of the scope.
        vm.prank(executor);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.NotAuthorized.selector, executor, FHEIF.CAP_ACCEPT_RESULT));
        ledger.acceptResult(operationId);
    }

    function test_FailureIsAResult() public {
        bytes32 quoteA = _input(supplierA, CLASS_QUOTE, keccak256("quote-a"));
        OperationRequest memory request = _operation(PROGRAM_BEST, bytes32(0), CLASS_STATE, _one(quoteA));
        vm.prank(client);
        bytes32 operationId = ledger.requestOperation(request);
        vm.prank(executor);
        ledger.failOperation(operationId, FHEIF.REASON_UNSUPPORTED);
        assertEq(uint8(ledger.operationOf(operationId).status), uint8(OperationStatus.FAILED));
        vm.prank(executor);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.InvalidState.selector, operationId));
        ledger.submitResult(operationId, _outputs(keccak256("state")));
    }

    function test_CancelOnlyBeforeAResult() public {
        bytes32 quoteA = _input(supplierA, CLASS_QUOTE, keccak256("quote-a"));
        OperationRequest memory request = _operation(PROGRAM_BEST, bytes32(0), CLASS_STATE, _one(quoteA));
        vm.prank(client);
        bytes32 operationId = ledger.requestOperation(request);
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.NotRequester.selector, stranger));
        ledger.cancelOperation(operationId);
        vm.prank(client);
        ledger.cancelOperation(operationId);
        assertEq(uint8(ledger.operationOf(operationId).status), uint8(OperationStatus.CANCELLED));
    }

    // Operations in flight when something changes

    function test_PolicyUpdateStrandsAnOperationInFlight() public {
        bytes32 quoteA = _input(supplierA, CLASS_QUOTE, keccak256("quote-a"));
        OperationRequest memory request = _operation(PROGRAM_BEST, bytes32(0), CLASS_STATE, _one(quoteA));
        vm.prank(client);
        bytes32 operationId = ledger.requestOperation(request);
        vm.prank(executor);
        bytes32 output = ledger.submitResult(operationId, _outputs(keccak256("state")))[0];
        vm.prank(controller);
        registry.updatePolicy(scopeId, PolicyInit(keccak256("policy-2"), address(authorizer), SuccessorRight.NARROW_ONLY));

        vm.prank(client);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.PolicyVersionMismatch.selector, uint64(1), uint64(2)));
        ledger.acceptResult(operationId);
        ledger.expireOperation(operationId);
        assertEq(uint8(ledger.operationOf(operationId).status), uint8(OperationStatus.EXPIRED));
        assertEq(uint8(ledger.objectOf(output).status), uint8(ObjectStatus.REJECTED));
    }

    function test_PauseHoldsAnOperationAndResumeLetsItFinish() public {
        bytes32 quoteA = _input(supplierA, CLASS_QUOTE, keccak256("quote-a"));
        OperationRequest memory request = _operation(PROGRAM_BEST, bytes32(0), CLASS_STATE, _one(quoteA));
        vm.prank(client);
        bytes32 operationId = ledger.requestOperation(request);
        vm.prank(controller);
        registry.pauseScope(scopeId);
        vm.prank(executor);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.ScopeNotActive.selector, scopeId, ScopeStatus.PAUSED));
        ledger.submitResult(operationId, _outputs(keccak256("state")));
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.NotExpired.selector, operationId));
        ledger.expireOperation(operationId);
        vm.prank(controller);
        registry.resumeScope(scopeId);
        vm.prank(executor);
        ledger.submitResult(operationId, _outputs(keccak256("state")));
    }

    function test_NewEpochStrandsAnOperationInFlight() public {
        bytes32 quoteA = _input(supplierA, CLASS_QUOTE, keccak256("quote-a"));
        OperationRequest memory request = _operation(PROGRAM_BEST, bytes32(0), CLASS_STATE, _one(quoteA));
        vm.prank(client);
        bytes32 operationId = ledger.requestOperation(request);
        vm.prank(keyAdmin);
        registry.openEpoch(keyContextId, _epoch(2), CarryOver.RETAIN);
        vm.prank(executor);
        vm.expectRevert(
            abi.encodeWithSelector(IFHEIFLedger.EpochNotUsable.selector, keyContextId, uint32(1), EpochStatus.RETIRED)
        );
        ledger.submitResult(operationId, _outputs(keccak256("state")));
        ledger.expireOperation(operationId);
        assertEq(uint8(ledger.operationOf(operationId).status), uint8(OperationStatus.EXPIRED));
    }

    function test_ExpiryByTimeAndByClosure() public {
        bytes32 quoteA = _input(supplierA, CLASS_QUOTE, keccak256("quote-a"));
        OperationRequest memory first = _operation(PROGRAM_BEST, bytes32(0), CLASS_STATE, _one(quoteA));
        OperationRequest memory second = _operation(PROGRAM_BEST, bytes32(0), CLASS_STATE, _one(quoteA));
        second.validUntil = uint64(block.timestamp + 10 hours);
        vm.startPrank(client);
        bytes32 firstId = ledger.requestOperation(first);
        bytes32 secondId = ledger.requestOperation(second);
        vm.stopPrank();
        vm.warp(block.timestamp + 2 hours);
        ledger.expireOperation(firstId);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.NotExpired.selector, secondId));
        ledger.expireOperation(secondId);
        vm.prank(controller);
        registry.closeScope(scopeId);
        ledger.expireOperation(secondId);
        assertEq(uint8(ledger.operationOf(secondId).status), uint8(OperationStatus.EXPIRED));
    }

    function test_UnknownIdsRevert() public {
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.UnknownSubject.selector, bytes32("x")));
        ledger.objectOf(bytes32("x"));
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.UnknownSubject.selector, bytes32("x")));
        ledger.operationOf(bytes32("x"));
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.UnknownSubject.selector, bytes32("x")));
        ledger.disclosureOf(bytes32("x"));
    }
}

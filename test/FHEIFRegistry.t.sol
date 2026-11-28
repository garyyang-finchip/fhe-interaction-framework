// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.20;

import "./FHEIFBase.sol";
import {IFHEIFAuthorizer} from "../assets/erc-9999/contracts/interfaces/IFHEIFAuthorizer.sol";

contract FHEIFRegistryTest is FHEIFBase {
    // Profiles

    function test_ProfileIdBindsDescriptorAndClass() public {
        bytes32 descriptor = keccak256("other-profile");
        bytes32 id = registry.registerProfile(descriptor, FHEIF.EVAL_TEST_ONLY, "ipfs://test");
        assertEq(id, keccak256(abi.encode(descriptor, FHEIF.EVAL_TEST_ONLY)));
        Profile memory profile = registry.profileOf(id);
        assertEq(profile.evaluationClass, FHEIF.EVAL_TEST_ONLY);
        assertEq(profile.registrant, address(this));
        // The same descriptor under another class is another profile, so a class cannot be swapped.
        bytes32 other = registry.registerProfile(descriptor, FHEIF.EVAL_HOMOMORPHIC, "ipfs://test");
        assertTrue(other != id);
    }

    function test_ProfileCannotBeRegisteredTwice() public {
        vm.expectRevert(abi.encodeWithSelector(IFHEIFRegistry.AlreadyExists.selector, profileId));
        registry.registerProfile(keccak256("profile"), FHEIF.EVAL_HOMOMORPHIC, "ipfs://again");
    }

    function test_ProfileNeedsDescriptorAndClass() public {
        vm.expectRevert(IFHEIFRegistry.ZeroValue.selector);
        registry.registerProfile(bytes32(0), FHEIF.EVAL_HOMOMORPHIC, "");
        vm.expectRevert(IFHEIFRegistry.ZeroValue.selector);
        registry.registerProfile(keccak256("x"), bytes32(0), "");
    }

    function test_UnknownProfileReverts() public {
        vm.expectRevert(abi.encodeWithSelector(IFHEIFRegistry.UnknownProfile.selector, bytes32("none")));
        registry.profileOf(bytes32("none"));
    }

    // Key contexts and epochs

    function test_KeyContextOpensFirstEpoch() public view {
        KeyContext memory context = registry.keyContextOf(keyContextId);
        assertEq(context.controller, keyAdmin);
        assertEq(context.profileId, profileId);
        assertEq(context.currentEpoch, 1);
        KeyEpoch memory epoch = registry.epochOf(keyContextId, 1);
        assertEq(uint8(epoch.status), uint8(EpochStatus.ACTIVE));
        assertEq(uint8(epoch.carryOver), uint8(CarryOver.NONE));
        assertEq(epoch.releaseQuorum, 3);
        assertEq(epoch.holderCount, 3);
        assertTrue(registry.isHolder(keyContextId, 1, supplierA));
        assertFalse(registry.isHolder(keyContextId, 1, executor));
    }

    function test_KeyContextNeedsKnownProfile() public {
        vm.expectRevert(abi.encodeWithSelector(IFHEIFRegistry.UnknownProfile.selector, bytes32("none")));
        registry.createKeyContext(bytes32("x"), bytes32("none"), keccak256("d"), "", _epoch(1));
    }

    function test_KeyContextIdIsPerCreator() public {
        vm.prank(keyAdmin);
        vm.expectRevert();
        registry.createKeyContext(bytes32("kc"), profileId, keccak256("d"), "", _epoch(1));
        // Another creator with the same salt gets another context.
        bytes32 other = registry.createKeyContext(bytes32("kc"), profileId, keccak256("d"), "", _epoch(1));
        assertTrue(other != keyContextId);
    }

    function test_EpochRejectsBadHolders() public {
        EpochInit memory init = _epoch(2);
        init.releaseQuorum = 4;
        vm.startPrank(keyAdmin);
        vm.expectRevert(IFHEIFRegistry.InvalidHolders.selector);
        registry.openEpoch(keyContextId, init, CarryOver.RETAIN);
        init.releaseQuorum = 0;
        vm.expectRevert(IFHEIFRegistry.InvalidHolders.selector);
        registry.openEpoch(keyContextId, init, CarryOver.RETAIN);
        init.releaseQuorum = 2;
        init.holders[1] = init.holders[0];
        vm.expectRevert(IFHEIFRegistry.InvalidHolders.selector);
        registry.openEpoch(keyContextId, init, CarryOver.RETAIN);
        init.holders = new address[](0);
        vm.expectRevert(IFHEIFRegistry.InvalidHolders.selector);
        registry.openEpoch(keyContextId, init, CarryOver.RETAIN);
        vm.stopPrank();
    }

    function test_OpenEpochRetainRetiresThePrevious() public {
        vm.prank(keyAdmin);
        uint32 epoch = registry.openEpoch(keyContextId, _epoch(2), CarryOver.RETAIN);
        assertEq(epoch, 2);
        assertEq(uint8(registry.epochOf(keyContextId, 1).status), uint8(EpochStatus.RETIRED));
        assertEq(uint8(registry.epochOf(keyContextId, 2).status), uint8(EpochStatus.ACTIVE));
        assertEq(uint8(registry.epochOf(keyContextId, 2).carryOver), uint8(CarryOver.RETAIN));
        assertTrue(registry.epochOf(keyContextId, 2).materialHash != registry.epochOf(keyContextId, 1).materialHash);
    }

    function test_OpenEpochResetRevokesThePrevious() public {
        vm.prank(keyAdmin);
        registry.openEpoch(keyContextId, _epoch(2), CarryOver.RESET);
        assertEq(uint8(registry.epochOf(keyContextId, 1).status), uint8(EpochStatus.REVOKED));
    }

    function test_OpenEpochNeedsCarryOver() public {
        vm.prank(keyAdmin);
        vm.expectRevert(IFHEIFRegistry.InvalidCarryOver.selector);
        registry.openEpoch(keyContextId, _epoch(2), CarryOver.NONE);
    }

    function test_HoldersAreThoseOfTheirEpoch() public {
        EpochInit memory init = _epoch(2);
        init.holders[1] = auditor;
        vm.prank(keyAdmin);
        registry.openEpoch(keyContextId, init, CarryOver.RETAIN);
        assertTrue(registry.isHolder(keyContextId, 1, supplierB));
        assertFalse(registry.isHolder(keyContextId, 2, supplierB));
        assertTrue(registry.isHolder(keyContextId, 2, auditor));
        assertFalse(registry.isHolder(keyContextId, 1, auditor));
    }

    function test_RevokeEpoch() public {
        vm.prank(keyAdmin);
        registry.revokeEpoch(keyContextId, 1);
        assertEq(uint8(registry.epochOf(keyContextId, 1).status), uint8(EpochStatus.REVOKED));
        vm.prank(keyAdmin);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFRegistry.InvalidEpochStatus.selector, EpochStatus.REVOKED));
        registry.revokeEpoch(keyContextId, 1);
    }

    function test_OnlyKeyControllerManagesEpochs() public {
        vm.expectRevert(abi.encodeWithSelector(IFHEIFRegistry.NotController.selector, controller));
        vm.prank(controller);
        registry.openEpoch(keyContextId, _epoch(2), CarryOver.RETAIN);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFRegistry.NotController.selector, controller));
        vm.prank(controller);
        registry.revokeEpoch(keyContextId, 1);
    }

    function test_KeyControlAndScopeControlAreSeparate() public {
        // The controller of the scope has no say over the key context, and the reverse.
        vm.prank(keyAdmin);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFRegistry.NotController.selector, keyAdmin));
        registry.pauseScope(scopeId);
        vm.prank(keyAdmin);
        registry.transferKeyContextControl(keyContextId, stranger);
        assertEq(registry.keyContextOf(keyContextId).controller, stranger);
        assertEq(registry.scopeOf(scopeId).controller, controller);
    }

    // Scopes and policy versions

    function test_ScopeStartsActiveAtVersionOne() public view {
        Scope memory scope = registry.scopeOf(scopeId);
        assertEq(uint8(scope.status), uint8(ScopeStatus.ACTIVE));
        assertEq(scope.policyVersion, 1);
        assertEq(scope.recordMode, FHEIF.RECORD_OPEN);
        Policy memory policy = registry.policyOf(scopeId, 1);
        assertEq(policy.authorizer, address(authorizer));
        assertEq(uint8(policy.successorRight), uint8(SuccessorRight.NARROW_ONLY));
    }

    function test_PolicyUpdateKeepsEarlierVersions() public {
        vm.prank(controller);
        uint64 version = registry.updatePolicy(
            scopeId, PolicyInit(keccak256("policy-2"), address(authorizer), SuccessorRight.GOVERN)
        );
        assertEq(version, 2);
        assertEq(registry.scopeOf(scopeId).policyVersion, 2);
        assertEq(registry.policyOf(scopeId, 1).policyHash, keccak256("policy-1"));
        assertEq(registry.policyOf(scopeId, 2).policyHash, keccak256("policy-2"));
    }

    function test_PolicyNeedsAuthorizer() public {
        vm.prank(controller);
        vm.expectRevert(IFHEIFRegistry.ZeroValue.selector);
        registry.updatePolicy(scopeId, PolicyInit(keccak256("p"), address(0), SuccessorRight.NARROW_ONLY));
    }

    function test_PauseResumeClose() public {
        vm.startPrank(controller);
        registry.pauseScope(scopeId);
        assertEq(uint8(registry.scopeOf(scopeId).status), uint8(ScopeStatus.PAUSED));
        registry.resumeScope(scopeId);
        registry.closeScope(scopeId);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFRegistry.InvalidScopeStatus.selector, ScopeStatus.CLOSED));
        registry.resumeScope(scopeId);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFRegistry.InvalidScopeStatus.selector, ScopeStatus.CLOSED));
        registry.updatePolicy(scopeId, PolicyInit(keccak256("p"), address(authorizer), SuccessorRight.NARROW_ONLY));
        vm.stopPrank();
    }

    function test_OnlyScopeControllerManagesScope() public {
        vm.startPrank(stranger);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFRegistry.NotController.selector, stranger));
        registry.pauseScope(scopeId);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFRegistry.NotController.selector, stranger));
        registry.updatePolicy(scopeId, PolicyInit(keccak256("p"), address(authorizer), SuccessorRight.NARROW_ONLY));
        vm.expectRevert(abi.encodeWithSelector(IFHEIFRegistry.NotController.selector, stranger));
        registry.admitKeyContext(scopeId, keyContextId);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFRegistry.NotController.selector, stranger));
        registry.defineView(scopeId, PROGRAM_CLIENT, keccak256("o"), keyContextId, _one(CLASS_STATE));
        vm.stopPrank();
    }

    function test_OneKeyContextCanServeTwoScopes() public {
        vm.startPrank(stranger);
        bytes32 second = registry.createScope(
            bytes32("second"),
            keccak256("d"),
            "",
            FHEIF.RECORD_COMMITTED,
            PolicyInit(keccak256("p"), address(authorizer), SuccessorRight.NARROW_ONLY)
        );
        registry.admitKeyContext(second, keyContextId);
        vm.stopPrank();
        assertTrue(registry.isKeyContextAdmitted(second, keyContextId));
        assertTrue(registry.isKeyContextAdmitted(scopeId, keyContextId));
    }

    function test_OneScopeCanAdmitTwoKeyContexts() public {
        bytes32 other = registry.createKeyContext(bytes32("other"), profileId, keccak256("d"), "", _epoch(7));
        vm.prank(controller);
        registry.admitKeyContext(scopeId, other);
        assertTrue(registry.isKeyContextAdmitted(scopeId, other));
        vm.prank(controller);
        registry.dismissKeyContext(scopeId, other);
        assertFalse(registry.isKeyContextAdmitted(scopeId, other));
    }

    // Views

    function test_ViewIdIsDerivedFromItsDefinition() public view {
        bytes32 expected = keccak256(
            abi.encode(
                scopeId, PROGRAM_CLIENT, keccak256("client-output"), keyContextId, keccak256(abi.encodePacked(_one(CLASS_STATE)))
            )
        );
        assertEq(clientView, expected);
        ViewDefinition memory definition = registry.viewOf(clientView);
        assertEq(definition.programHash, PROGRAM_CLIENT);
        assertEq(definition.inputClasses.length, 1);
        assertEq(definition.policyVersion, 1);
        assertFalse(definition.retired);
    }

    function test_ViewCannotBeDefinedTwice() public {
        vm.prank(controller);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFRegistry.AlreadyExists.selector, clientView));
        registry.defineView(scopeId, PROGRAM_CLIENT, keccak256("client-output"), keyContextId, _one(CLASS_STATE));
    }

    function test_ViewNeedsAdmittedKeyContext() public {
        bytes32 other = registry.createKeyContext(bytes32("other"), profileId, keccak256("d"), "", _epoch(7));
        vm.prank(controller);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFRegistry.KeyContextNotAdmitted.selector, scopeId, other));
        registry.defineView(scopeId, PROGRAM_CLIENT, keccak256("o"), other, _one(CLASS_STATE));
    }

    function test_RetireView() public {
        vm.prank(controller);
        registry.retireView(clientView);
        assertTrue(registry.viewOf(clientView).retired);
    }

    function test_SupportsInterface() public view {
        assertTrue(registry.supportsInterface(type(IFHEIFRegistry).interfaceId));
        assertTrue(registry.supportsInterface(0x01ffc9a7));
        assertFalse(registry.supportsInterface(0xffffffff));
        assertTrue(ledger.supportsInterface(type(IFHEIFLedger).interfaceId));
        assertTrue(authorizer.supportsInterface(type(IFHEIFAuthorizer).interfaceId));
    }
}

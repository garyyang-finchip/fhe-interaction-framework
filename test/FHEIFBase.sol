// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {FHEIFRegistry} from "../assets/erc-8525/contracts/FHEIFRegistry.sol";
import {FHEIFLedger} from "../assets/erc-8525/contracts/FHEIFLedger.sol";
import {FHEIFGrantAuthorizer} from "../assets/erc-8525/contracts/modules/FHEIFGrantAuthorizer.sol";
import {IFHEIFRegistry} from "../assets/erc-8525/contracts/interfaces/IFHEIFRegistry.sol";
import {IFHEIFLedger} from "../assets/erc-8525/contracts/interfaces/IFHEIFLedger.sol";
import "../assets/erc-8525/contracts/interfaces/FHEIFTypes.sol";

/// Shared setting of the tests: one scope for a private matching of two quotes against a cap.
/// Suppliers A and B and the client C hold the shares of the key; the executor E holds none.
abstract contract FHEIFBase is Test {
    FHEIFRegistry internal registry;
    FHEIFLedger internal ledger;
    FHEIFGrantAuthorizer internal authorizer;

    uint256 internal constant START = 1_800_000_000;
    uint256 internal constant KEY_A = 0xA11CE;
    uint256 internal constant KEY_B = 0xB0B;
    uint256 internal constant KEY_C = 0xC11E;
    address internal controller = makeAddr("controller");
    address internal keyAdmin = makeAddr("keyAdmin");
    address internal supplierA = vm.addr(KEY_A);
    address internal supplierB = vm.addr(KEY_B);
    address internal client = vm.addr(KEY_C);
    address internal executor = makeAddr("executor");
    address internal auditor = makeAddr("auditor");
    address internal stranger = makeAddr("stranger");

    bytes32 internal constant CLASS_QUOTE = keccak256("example.class.quote");
    bytes32 internal constant CLASS_CAP = keccak256("example.class.cap");
    bytes32 internal constant CLASS_STATE = keccak256("example.class.match-state");
    bytes32 internal constant CLASS_VIEW = keccak256("example.class.view-output");
    bytes32 internal constant PROGRAM_BEST = keccak256("example.program.best-quote");
    bytes32 internal constant PROGRAM_CLIENT = keccak256("example.program.client-view");
    bytes32 internal constant PROGRAM_PUBLIC = keccak256("example.program.public-view");

    bytes32 internal profileId;
    bytes32 internal keyContextId;
    bytes32 internal scopeId;
    bytes32 internal clientView;
    bytes32 internal publicView;
    bytes32 internal auditView;
    uint256 internal nonce;

    function setUp() public virtual {
        vm.warp(START);
        registry = new FHEIFRegistry();
        ledger = new FHEIFLedger(address(registry));
        authorizer = new FHEIFGrantAuthorizer(address(registry));

        profileId = registry.registerProfile(keccak256("profile"), FHEIF.EVAL_HOMOMORPHIC, "ipfs://profile");

        vm.prank(keyAdmin);
        keyContextId =
            registry.createKeyContext(bytes32("kc"), profileId, keccak256("kc-descriptor"), "ipfs://kc", _epoch(1));

        vm.startPrank(controller);
        scopeId = registry.createScope(
            bytes32("scope"),
            keccak256("scope-descriptor"),
            "ipfs://scope",
            FHEIF.RECORD_OPEN,
            PolicyInit(keccak256("policy-1"), address(authorizer), SuccessorRight.NARROW_ONLY)
        );
        registry.admitKeyContext(scopeId, keyContextId);
        clientView = registry.defineView(scopeId, PROGRAM_CLIENT, keccak256("client-output"), keyContextId, _one(CLASS_STATE));
        publicView = registry.defineView(scopeId, PROGRAM_PUBLIC, keccak256("public-output"), keyContextId, _one(CLASS_STATE));
        auditView =
            registry.defineView(scopeId, FHEIF.PROGRAM_IDENTITY, keccak256("state-as-is"), keyContextId, _one(CLASS_STATE));

        _grant(supplierA, FHEIF.CAP_SUBMIT_INPUT, CLASS_QUOTE, 0);
        _grant(supplierB, FHEIF.CAP_SUBMIT_INPUT, CLASS_QUOTE, 0);
        _grant(client, FHEIF.CAP_SUBMIT_INPUT, CLASS_CAP, 0);
        _grant(client, FHEIF.CAP_REQUEST_OPERATION, 0, 0);
        _grant(executor, FHEIF.CAP_EXECUTE_OPERATION, 0, 0);
        _grant(client, FHEIF.CAP_ACCEPT_RESULT, 0, 0);
        _grant(client, FHEIF.CAP_REQUEST_DISCLOSURE, 0, clientView);
        _grant(client, FHEIF.CAP_RECEIVE_VIEW, 0, clientView);
        _grant(client, FHEIF.CAP_REQUEST_DISCLOSURE, 0, publicView);
        _grant(FHEIF.AUDIENCE_PUBLIC, FHEIF.CAP_RECEIVE_VIEW, 0, publicView);
        _grant(auditor, FHEIF.CAP_REQUEST_DISCLOSURE, CLASS_STATE, auditView);
        _grant(auditor, FHEIF.CAP_RECEIVE_VIEW, CLASS_STATE, auditView);
        _grant(controller, FHEIF.CAP_APPROVE_DISCLOSURE, 0, 0);
        _grant(client, FHEIF.CAP_APPROVE_DISCLOSURE, CLASS_STATE, auditView);
        authorizer.setRequiredApprovals(scopeId, CLASS_STATE, auditView, 2);
        vm.stopPrank();
    }

    // Builders

    function _one(bytes32 value) internal pure returns (bytes32[] memory list) {
        list = new bytes32[](1);
        list[0] = value;
    }

    function _two(bytes32 a, bytes32 b) internal pure returns (bytes32[] memory list) {
        list = new bytes32[](2);
        list[0] = a;
        list[1] = b;
    }

    function _epoch(uint256 tag) internal view returns (EpochInit memory init) {
        address[] memory holders = new address[](3);
        holders[0] = supplierA;
        holders[1] = supplierB;
        holders[2] = client;
        init = EpochInit(keccak256(abi.encode("material", tag)), keccak256(abi.encode("access", tag)), 3, holders);
    }

    function _terms(address subject, bytes32 capability, bytes32 classId, bytes32 resource)
        internal
        view
        returns (FHEIFGrantAuthorizer.GrantTerms memory)
    {
        return FHEIFGrantAuthorizer.GrantTerms(
            subject, capability, classId, resource, uint64(block.timestamp), type(uint64).max, false
        );
    }

    /// Writes a grant in the default scope. The caller must already act as the controller.
    function _grant(address subject, bytes32 capability, bytes32 classId, bytes32 resource) internal returns (bytes32) {
        return authorizer.grant(scopeId, _terms(subject, capability, classId, resource));
    }

    function _input(address submitter, bytes32 classId, bytes32 commitment) internal returns (bytes32 objectId) {
        vm.prank(submitter);
        objectId = ledger.submitInput(InputSubmission(scopeId, keyContextId, 1, classId, commitment, "store://x"));
    }

    function _operation(bytes32 programHash, bytes32 viewId, bytes32 outputClass, bytes32[] memory inputs)
        internal
        returns (OperationRequest memory request)
    {
        request = OperationRequest({
            scopeId: scopeId,
            policyVersion: registry.scopeOf(scopeId).policyVersion,
            keyContextId: keyContextId,
            inputEpoch: 1,
            outputEpoch: 1,
            programHash: programHash,
            viewId: viewId,
            outputClass: outputClass,
            inputs: inputs,
            requester: client,
            executor: executor,
            nonce: ++nonce,
            validUntil: uint64(block.timestamp + 1 hours)
        });
    }

    function _outputs(bytes32 commitment) internal pure returns (OutputSubmission[] memory outputs) {
        outputs = new OutputSubmission[](1);
        outputs[0] = OutputSubmission(commitment, "store://out");
    }

    /// Runs one operation to acceptance and returns its single output.
    function _run(bytes32 programHash, bytes32 viewId, bytes32 outputClass, bytes32[] memory inputs, bytes32 commitment)
        internal
        returns (bytes32 objectId)
    {
        OperationRequest memory request = _operation(programHash, viewId, outputClass, inputs);
        vm.prank(client);
        bytes32 operationId = ledger.requestOperation(request);
        vm.prank(executor);
        objectId = ledger.submitResult(operationId, _outputs(commitment))[0];
        vm.prank(client);
        ledger.acceptResult(operationId);
    }

    /// Two quotes and a cap in, the encrypted match state out.
    function _state() internal returns (bytes32 stateId) {
        bytes32 quoteA = _input(supplierA, CLASS_QUOTE, keccak256("quote-a"));
        bytes32 quoteB = _input(supplierB, CLASS_QUOTE, keccak256("quote-b"));
        bytes32 cap = _input(client, CLASS_CAP, keccak256("cap"));
        bytes32[] memory inputs = new bytes32[](3);
        inputs[0] = quoteA;
        inputs[1] = quoteB;
        inputs[2] = cap;
        stateId = _run(PROGRAM_BEST, bytes32(0), CLASS_STATE, inputs, keccak256("state"));
    }

    function _clientViewObject(bytes32 stateId) internal returns (bytes32) {
        return _run(PROGRAM_CLIENT, clientView, CLASS_VIEW, _one(stateId), keccak256("client-view"));
    }

    function _disclosure(bytes32 objectId, bytes32 viewId, address audience, address requester)
        internal
        returns (DisclosureRequest memory request)
    {
        request = DisclosureRequest({
            scopeId: scopeId,
            objectId: objectId,
            viewId: viewId,
            keyContextId: keyContextId,
            keyEpoch: 1,
            policyVersion: registry.scopeOf(scopeId).policyVersion,
            audience: audience,
            deliveryKeyHash: keccak256(abi.encode("delivery", audience)),
            requester: requester,
            nonce: ++nonce,
            validAfter: uint64(block.timestamp),
            validUntil: uint64(block.timestamp + 1 hours)
        });
    }

    function _attestAll(bytes32 disclosureId) internal {
        vm.prank(supplierA);
        ledger.attestRelease(disclosureId);
        vm.prank(supplierB);
        ledger.attestRelease(disclosureId);
        vm.prank(client);
        ledger.attestRelease(disclosureId);
    }

    function _sign(uint256 key, bytes32 digest) internal pure returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(key, digest);
        return abi.encodePacked(r, s, v);
    }
}

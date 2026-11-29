// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {stdJson} from "forge-std/StdJson.sol";
import {FHEIFRegistry} from "../assets/erc-8525/contracts/FHEIFRegistry.sol";
import {FHEIFLedger} from "../assets/erc-8525/contracts/FHEIFLedger.sol";
import {IFHEIFRegistry} from "../assets/erc-8525/contracts/interfaces/IFHEIFRegistry.sol";
import {IFHEIFLedger} from "../assets/erc-8525/contracts/interfaces/IFHEIFLedger.sol";
import {IFHEIFAuthorizer} from "../assets/erc-8525/contracts/interfaces/IFHEIFAuthorizer.sol";
import {AllowAll} from "./mocks/AllowAll.sol";
import "../assets/erc-8525/contracts/interfaces/FHEIFTypes.sol";

/// Replays the vectors, which were written by an implementation outside Solidity, against the contracts.
contract FHEIFVectorsTest is Test {
    using stdJson for string;

    string internal constants = vm.readFile("assets/erc-8525/vectors/constants.json");
    string internal ids = vm.readFile("assets/erc-8525/vectors/identifiers.json");

    function _id(string memory name) internal view returns (bytes32) {
        return constants.readBytes32(string.concat(".identifiers['", name, "']"));
    }

    function test_WellKnownIdentifiers() public view {
        assertEq(FHEIF.EVAL_HOMOMORPHIC, _id("fheif.evaluation.homomorphic"));
        assertEq(FHEIF.EVAL_MIXED, _id("fheif.evaluation.mixed"));
        assertEq(FHEIF.EVAL_TEST_ONLY, _id("fheif.evaluation.test-only"));
        assertEq(FHEIF.RECORD_OPEN, _id("fheif.record.open"));
        assertEq(FHEIF.RECORD_COMMITTED, _id("fheif.record.committed"));
        assertEq(FHEIF.CAP_SUBMIT_INPUT, _id("fheif.capability.submit-input"));
        assertEq(FHEIF.CAP_REQUEST_OPERATION, _id("fheif.capability.request-operation"));
        assertEq(FHEIF.CAP_EXECUTE_OPERATION, _id("fheif.capability.execute-operation"));
        assertEq(FHEIF.CAP_ACCEPT_RESULT, _id("fheif.capability.accept-result"));
        assertEq(FHEIF.CAP_REQUEST_DISCLOSURE, _id("fheif.capability.request-disclosure"));
        assertEq(FHEIF.CAP_RECEIVE_VIEW, _id("fheif.capability.receive-view"));
        assertEq(FHEIF.CAP_APPROVE_DISCLOSURE, _id("fheif.capability.approve-disclosure"));
        assertEq(FHEIF.CAP_ANCHOR_RECORD, _id("fheif.capability.anchor-record"));
        assertEq(FHEIF.PROGRAM_IDENTITY, _id("fheif.program.identity"));
        assertEq(FHEIF.PROP_INPUT_WELL_FORMED, _id("fheif.proposition.input-well-formed"));
        assertEq(FHEIF.PROP_INPUT_CONSTRAINT, _id("fheif.proposition.input-constraint"));
        assertEq(FHEIF.PROP_OPERATION_CORRECT, _id("fheif.proposition.operation-correct"));
        assertEq(FHEIF.PROP_DECRYPTION_CORRECT, _id("fheif.proposition.decryption-correct"));
        assertEq(FHEIF.PROP_DISCLOSURE_AUTHORIZED, _id("fheif.proposition.disclosure-authorized"));
        assertEq(FHEIF.PROP_BUSINESS_ACCEPTED, _id("fheif.proposition.business-accepted"));
        assertEq(FHEIF.MECH_NONE, _id("fheif.mechanism.none"));
        assertEq(FHEIF.MECH_SELF_DECLARED, _id("fheif.mechanism.self-declared"));
        assertEq(FHEIF.MECH_REEXECUTION, _id("fheif.mechanism.re-execution"));
        assertEq(FHEIF.MECH_COMMITTEE, _id("fheif.mechanism.committee"));
        assertEq(FHEIF.MECH_ZK_PROOF, _id("fheif.mechanism.zk-proof"));
        assertEq(FHEIF.MECH_TEE_ATTESTATION, _id("fheif.mechanism.tee-attestation"));
        assertEq(FHEIF.MECH_OPTIMISTIC_CHALLENGE, _id("fheif.mechanism.optimistic-challenge"));
        assertEq(FHEIF.MECH_DESIGNATED_VERIFIER, _id("fheif.mechanism.designated-verifier"));
        assertEq(FHEIF.MECH_LEDGER_STATE, _id("fheif.mechanism.ledger-state"));
        assertEq(FHEIF.REASON_UNSUPPORTED, _id("fheif.reason.unsupported"));
        assertEq(FHEIF.REASON_INCOMPATIBLE, _id("fheif.reason.incompatible"));
        assertEq(FHEIF.REASON_UNDETERMINABLE, _id("fheif.reason.undeterminable"));
        assertEq(FHEIF.REASON_RESOURCE, _id("fheif.reason.resource"));
        assertEq(FHEIF.REASON_EXPIRED, _id("fheif.reason.expired"));
        assertEq(FHEIF.REASON_NOT_YET_VALID, _id("fheif.reason.not-yet-valid"));
        assertEq(FHEIF.REASON_SCOPE_PAUSED, _id("fheif.reason.scope-paused"));
        assertEq(FHEIF.REASON_SCOPE_CLOSED, _id("fheif.reason.scope-closed"));
        assertEq(FHEIF.REASON_POLICY_SUPERSEDED, _id("fheif.reason.policy-superseded"));
        assertEq(FHEIF.REASON_EPOCH_NOT_USABLE, _id("fheif.reason.epoch-not-usable"));
        assertEq(FHEIF.REASON_VIEW_RETIRED, _id("fheif.reason.view-retired"));
        assertEq(FHEIF.REASON_NOT_AUTHORIZED, _id("fheif.reason.not-authorized"));
        assertEq(FHEIF.KIND_DISCLOSURE_RECORD, _id("fheif.record-kind.disclosure"));
        assertEq(FHEIF.KIND_BATCH_ROOT, _id("fheif.record-kind.batch-root"));
        assertEq(FHEIF.AUDIENCE_PUBLIC, constants.readAddress(".audiencePublic"));
    }

    function test_InterfaceIdentifiers() public view {
        assertEq(type(IFHEIFRegistry).interfaceId, bytes4(constants.readBytes(".interfaceIds.IFHEIFRegistry")));
        assertEq(type(IFHEIFLedger).interfaceId, bytes4(constants.readBytes(".interfaceIds.IFHEIFLedger")));
        assertEq(type(IFHEIFAuthorizer).interfaceId, bytes4(constants.readBytes(".interfaceIds.IFHEIFAuthorizer")));
    }

    function test_IdentifiersAndTypedData() public {
        vm.chainId(ids.readUint(".chainId"));
        address registryAt = ids.readAddress(".registry");
        address ledgerAt = ids.readAddress(".ledger");
        deployCodeTo("FHEIFRegistry.sol:FHEIFRegistry", registryAt);
        deployCodeTo("FHEIFLedger.sol:FHEIFLedger", abi.encode(registryAt), ledgerAt);
        FHEIFRegistry registry = FHEIFRegistry(registryAt);
        FHEIFLedger ledger = FHEIFLedger(ledgerAt);
        AllowAll allow = new AllowAll();
        vm.warp(1_850_000_000);

        assertEq(ledger.OPERATION_REQUEST_TYPEHASH(), constants.readBytes32(".typeHashes.OperationRequest"));
        assertEq(ledger.DISCLOSURE_REQUEST_TYPEHASH(), constants.readBytes32(".typeHashes.DisclosureRequest"));
        assertEq(ledger.DOMAIN_SEPARATOR(), ids.readBytes32(".operation.domainSeparator"));

        // Profile, key context, scope, view.
        bytes32 profileId = registry.registerProfile(
            ids.readBytes32(".profile.descriptorHash"), ids.readBytes32(".profile.evaluationClass"), ""
        );
        assertEq(profileId, ids.readBytes32(".profile.profileId"));

        address[] memory holders = new address[](1);
        holders[0] = address(0xBEEF);
        vm.prank(ids.readAddress(".keyContext.creator"));
        bytes32 keyContextId = registry.createKeyContext(
            ids.readBytes32(".keyContext.salt"),
            profileId,
            keccak256("d"),
            "",
            EpochInit(keccak256("m"), keccak256("a"), 1, holders)
        );
        assertEq(keyContextId, ids.readBytes32(".keyContext.keyContextId"));

        address creator = ids.readAddress(".scope.creator");
        vm.startPrank(creator);
        bytes32 scopeId = registry.createScope(
            ids.readBytes32(".scope.salt"),
            keccak256("d"),
            "",
            FHEIF.RECORD_OPEN,
            PolicyInit(keccak256("p"), address(allow), SuccessorRight.NARROW_ONLY)
        );
        assertEq(scopeId, ids.readBytes32(".scope.scopeId"));
        registry.admitKeyContext(scopeId, keyContextId);
        bytes32 viewId = registry.defineView(
            scopeId,
            ids.readBytes32(".view.programHash"),
            ids.readBytes32(".view.outputHash"),
            keyContextId,
            ids.readBytes32Array(".view.inputClasses")
        );
        vm.stopPrank();
        assertEq(viewId, ids.readBytes32(".view.viewId"));

        // Input object.
        vm.prank(ids.readAddress(".inputObject.submitter"));
        bytes32 inputId = ledger.submitInput(
            InputSubmission(
                scopeId,
                keyContextId,
                uint32(ids.readUint(".inputObject.keyEpoch")),
                ids.readBytes32(".inputObject.classId"),
                ids.readBytes32(".inputObject.commitment"),
                ""
            )
        );
        assertEq(inputId, ids.readBytes32(".inputObject.objectId"));

        // Operation request, admitted on the signature in the vector.
        OperationRequest memory operation = OperationRequest({
            scopeId: scopeId,
            policyVersion: uint64(ids.readUint(".operation.request.policyVersion")),
            keyContextId: keyContextId,
            inputEpoch: uint32(ids.readUint(".operation.request.inputEpoch")),
            outputEpoch: uint32(ids.readUint(".operation.request.outputEpoch")),
            programHash: ids.readBytes32(".operation.request.programHash"),
            viewId: viewId,
            outputClass: ids.readBytes32(".operation.request.outputClass"),
            inputs: ids.readBytes32Array(".operation.request.inputs"),
            requester: ids.readAddress(".operation.request.requester"),
            executor: ids.readAddress(".operation.request.executor"),
            nonce: ids.readUint(".operation.request.nonce"),
            validUntil: uint64(ids.readUint(".operation.request.validUntil"))
        });
        bytes32 operationId = ids.readBytes32(".operation.operationId");
        assertEq(ledger.hashOperationRequest(operation), operationId);
        assertEq(
            ledger.requestOperationWithSignature(operation, ids.readBytes(".operation.signature")), operationId
        );

        // Output object.
        OutputSubmission[] memory outputs = new OutputSubmission[](1);
        outputs[0] = OutputSubmission(ids.readBytes32(".outputObject.commitment"), "");
        vm.prank(operation.executor);
        bytes32 outputId = ledger.submitResult(operationId, outputs)[0];
        assertEq(outputId, ids.readBytes32(".outputObject.objectId"));
        ledger.acceptResult(operationId);

        // Disclosure request, recorded on the signature in the vector.
        DisclosureRequest memory disclosure = DisclosureRequest({
            scopeId: scopeId,
            objectId: outputId,
            viewId: viewId,
            keyContextId: keyContextId,
            keyEpoch: uint32(ids.readUint(".disclosure.request.keyEpoch")),
            policyVersion: uint64(ids.readUint(".disclosure.request.policyVersion")),
            audience: ids.readAddress(".disclosure.request.audience"),
            deliveryKeyHash: ids.readBytes32(".disclosure.request.deliveryKeyHash"),
            requester: ids.readAddress(".disclosure.request.requester"),
            nonce: ids.readUint(".disclosure.request.nonce"),
            validAfter: uint64(ids.readUint(".disclosure.request.validAfter")),
            validUntil: uint64(ids.readUint(".disclosure.request.validUntil"))
        });
        bytes32 disclosureId = ids.readBytes32(".disclosure.disclosureId");
        assertEq(ledger.hashDisclosureRequest(disclosure), disclosureId);
        assertEq(
            ledger.requestDisclosureWithSignature(disclosure, ids.readBytes(".disclosure.signature")), disclosureId
        );
        assertEq(uint8(ledger.disclosureOf(disclosureId).status), uint8(DisclosureStatus.AUTHORIZED));

        // Committed record and batch.
        assertTrue(
            ledger.verifyRecordOpening(
                ids.readBytes32(".record.commitment"), ids.readBytes32(".record.recordHash"), ids.readBytes32(".record.salt")
            )
        );
        bytes32[] memory leaves = ids.readBytes32Array(".batch.leaves");
        assertTrue(
            ledger.verifyBatchMembership(
                ids.readBytes32(".batch.root"), leaves[ids.readUint(".batch.leafIndex")], ids.readBytes32Array(".batch.proof")
            )
        );
    }
}

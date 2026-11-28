// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.20;

import "./FHEIFBase.sol";
import {Wallet1271} from "./mocks/Wallet1271.sol";

/// Requests and grants carried by signatures: externally owned accounts and contract accounts.
contract FHEIFSignaturesTest is FHEIFBase {
    bytes32 internal state;
    bytes32 internal viewObject;
    Wallet1271 internal wallet;
    uint256 internal constant WALLET_KEY = 0xD00D;

    function setUp() public override {
        super.setUp();
        state = _state();
        viewObject = _clientViewObject(state);
        wallet = new Wallet1271(vm.addr(WALLET_KEY));
        vm.startPrank(controller);
        _grant(address(wallet), FHEIF.CAP_REQUEST_OPERATION, 0, 0);
        _grant(address(wallet), FHEIF.CAP_REQUEST_DISCLOSURE, 0, clientView);
        _grant(address(wallet), FHEIF.CAP_RECEIVE_VIEW, 0, clientView);
        vm.stopPrank();
    }

    function test_DomainSeparator() public view {
        bytes32 expected = keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
                keccak256("FHE Interaction Framework"),
                keccak256("1"),
                block.chainid,
                address(ledger)
            )
        );
        assertEq(ledger.DOMAIN_SEPARATOR(), expected);
    }

    function test_DomainSeparatorFollowsTheChain() public {
        bytes32 before = ledger.DOMAIN_SEPARATOR();
        vm.chainId(424242);
        assertTrue(ledger.DOMAIN_SEPARATOR() != before);
    }

    function test_RequestIdIsTheTypedDataDigest() public view {
        bytes32[] memory inputs = _one(state);
        OperationRequest memory request = OperationRequest({
            scopeId: scopeId,
            policyVersion: 1,
            keyContextId: keyContextId,
            inputEpoch: 1,
            outputEpoch: 1,
            programHash: PROGRAM_CLIENT,
            viewId: clientView,
            outputClass: CLASS_VIEW,
            inputs: inputs,
            requester: client,
            executor: executor,
            nonce: 99,
            validUntil: 1_900_000_000
        });
        bytes32 structHash = keccak256(
            abi.encode(
                ledger.OPERATION_REQUEST_TYPEHASH(),
                request.scopeId,
                request.policyVersion,
                request.keyContextId,
                request.inputEpoch,
                request.outputEpoch,
                request.programHash,
                request.viewId,
                request.outputClass,
                keccak256(abi.encodePacked(inputs)),
                request.requester,
                request.executor,
                request.nonce,
                request.validUntil
            )
        );
        assertEq(
            ledger.hashOperationRequest(request),
            keccak256(abi.encodePacked("\x19\x01", ledger.DOMAIN_SEPARATOR(), structHash))
        );
    }

    function test_OperationOnASignatureOfTheRequester() public {
        OperationRequest memory request = _operation(PROGRAM_PUBLIC, publicView, CLASS_VIEW, _one(state));
        bytes32 digest = ledger.hashOperationRequest(request);
        // Anybody carries the signed request to the ledger.
        vm.prank(stranger);
        bytes32 operationId = ledger.requestOperationWithSignature(request, _sign(KEY_C, digest));
        assertEq(operationId, digest);
        assertEq(ledger.operationOf(operationId).request.requester, client);
    }

    function test_SignatureOfAnotherAccountIsRefused() public {
        OperationRequest memory request = _operation(PROGRAM_PUBLIC, publicView, CLASS_VIEW, _one(state));
        bytes32 digest = ledger.hashOperationRequest(request);
        vm.expectRevert(IFHEIFLedger.InvalidSignature.selector);
        ledger.requestOperationWithSignature(request, _sign(KEY_A, digest));
        vm.expectRevert(IFHEIFLedger.InvalidSignature.selector);
        ledger.requestOperationWithSignature(request, hex"1234");
    }

    function test_ASignedRequestCannotBeAltered() public {
        DisclosureRequest memory request = _disclosure(viewObject, clientView, client, client);
        bytes memory signature = _sign(KEY_C, ledger.hashDisclosureRequest(request));
        request.audience = stranger;
        vm.expectRevert(IFHEIFLedger.InvalidSignature.selector);
        ledger.requestDisclosureWithSignature(request, signature);
    }

    function test_ASignedRequestIsUsedOnce() public {
        DisclosureRequest memory request = _disclosure(viewObject, clientView, client, client);
        bytes32 digest = ledger.hashDisclosureRequest(request);
        bytes memory signature = _sign(KEY_C, digest);
        vm.prank(stranger);
        ledger.requestDisclosureWithSignature(request, signature);
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(IFHEIFLedger.RequestAlreadyUsed.selector, digest));
        ledger.requestDisclosureWithSignature(request, signature);
    }

    function test_ASignedRequestIsBoundToThisLedger() public {
        FHEIFLedger other = new FHEIFLedger(address(registry));
        DisclosureRequest memory request = _disclosure(viewObject, clientView, client, client);
        bytes memory signature = _sign(KEY_C, ledger.hashDisclosureRequest(request));
        assertTrue(other.hashDisclosureRequest(request) != ledger.hashDisclosureRequest(request));
        vm.expectRevert(IFHEIFLedger.InvalidSignature.selector);
        other.requestDisclosureWithSignature(request, signature);
    }

    function test_MalleableSignatureIsRefused() public {
        DisclosureRequest memory request = _disclosure(viewObject, clientView, client, client);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(KEY_C, ledger.hashDisclosureRequest(request));
        bytes32 flipped = bytes32(0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141 - uint256(s));
        bytes memory twin = abi.encodePacked(r, flipped, v == 27 ? uint8(28) : uint8(27));
        vm.expectRevert(IFHEIFLedger.InvalidSignature.selector);
        ledger.requestDisclosureWithSignature(request, twin);
    }

    // Contract accounts

    function test_ContractAccountRequestsBySignature() public {
        DisclosureRequest memory request = _disclosure(viewObject, clientView, address(wallet), address(wallet));
        bytes32 digest = ledger.hashDisclosureRequest(request);
        bytes32 id = ledger.requestDisclosureWithSignature(request, _sign(WALLET_KEY, digest));
        assertEq(uint8(ledger.disclosureOf(id).status), uint8(DisclosureStatus.AUTHORIZED));
        assertEq(ledger.disclosureOf(id).request.requester, address(wallet));
    }

    function test_ContractAccountRefusesAnotherKey() public {
        DisclosureRequest memory request = _disclosure(viewObject, clientView, address(wallet), address(wallet));
        bytes32 digest = ledger.hashDisclosureRequest(request);
        vm.expectRevert(IFHEIFLedger.InvalidSignature.selector);
        ledger.requestDisclosureWithSignature(request, _sign(KEY_A, digest));
    }

    function test_AnAdmittedRequestOutlivesAChangeOfTheSigner() public {
        DisclosureRequest memory request = _disclosure(viewObject, clientView, address(wallet), address(wallet));
        bytes32 digest = ledger.hashDisclosureRequest(request);
        bytes32 id = ledger.requestDisclosureWithSignature(request, _sign(WALLET_KEY, digest));
        // The account drops the key. What the ledger recorded stands and is released on its own terms.
        wallet.setSigner(address(0));
        _attestAll(id);
        assertEq(uint8(ledger.disclosureOf(id).status), uint8(DisclosureStatus.RELEASED));
    }

    function test_ASignatureNotYetAdmittedIsCheckedAgainstTheSignerAsItIsNow() public {
        DisclosureRequest memory request = _disclosure(viewObject, clientView, address(wallet), address(wallet));
        bytes memory signature = _sign(WALLET_KEY, ledger.hashDisclosureRequest(request));
        wallet.setSigner(address(0));
        vm.expectRevert(IFHEIFLedger.InvalidSignature.selector);
        ledger.requestDisclosureWithSignature(request, signature);
    }

    function test_ContractAccountCanAlsoCallDirectly() public {
        OperationRequest memory request = _operation(PROGRAM_PUBLIC, publicView, CLASS_VIEW, _one(state));
        request.requester = address(wallet);
        bytes memory result =
            wallet.call(address(ledger), abi.encodeWithSelector(IFHEIFLedger.requestOperation.selector, request));
        bytes32 operationId = abi.decode(result, (bytes32));
        assertEq(uint8(ledger.operationOf(operationId).status), uint8(OperationStatus.ADMITTED));
    }

    // Signed grants of the example authorizer

    function _signedTerms() internal view returns (FHEIFGrantAuthorizer.GrantTerms memory) {
        return _terms(stranger, FHEIF.CAP_SUBMIT_INPUT, CLASS_QUOTE, 0);
    }

    function test_GrantOnASignatureOfTheController() public {
        // A scope controlled by an externally owned account.
        vm.startPrank(client);
        bytes32 mine = registry.createScope(
            bytes32("mine"),
            keccak256("d"),
            "",
            FHEIF.RECORD_OPEN,
            PolicyInit(keccak256("p"), address(authorizer), SuccessorRight.NARROW_ONLY)
        );
        vm.stopPrank();
        FHEIFGrantAuthorizer.GrantTerms memory terms = _signedTerms();
        bytes32 digest = authorizer.hashGrant(mine, terms, 1);
        vm.prank(stranger);
        bytes32 grantId = authorizer.grantWithSignature(mine, terms, 1, _sign(KEY_C, digest));
        assertEq(grantId, digest);
        assertTrue(authorizer.isAuthorized(mine, 1, stranger, FHEIF.CAP_SUBMIT_INPUT, CLASS_QUOTE, 0));
        // The same signed grant is written once.
        vm.expectRevert(abi.encodeWithSelector(FHEIFGrantAuthorizer.GrantExists.selector, digest));
        authorizer.grantWithSignature(mine, terms, 1, _sign(KEY_C, digest));
        // A signature of anybody else writes nothing.
        bytes32 next = authorizer.hashGrant(mine, terms, 2);
        vm.expectRevert(FHEIFGrantAuthorizer.InvalidSignature.selector);
        authorizer.grantWithSignature(mine, terms, 2, _sign(KEY_A, next));
    }

    function test_GrantSignedByAContractControllerStandsAfterItsKeyChanges() public {
        bytes memory created = wallet.call(
            address(registry),
            abi.encodeWithSelector(
                IFHEIFRegistry.createScope.selector,
                bytes32("wallet-scope"),
                keccak256("d"),
                "",
                FHEIF.RECORD_OPEN,
                PolicyInit(keccak256("p"), address(authorizer), SuccessorRight.NARROW_ONLY)
            )
        );
        bytes32 walletScope = abi.decode(created, (bytes32));
        FHEIFGrantAuthorizer.GrantTerms memory terms = _signedTerms();
        bytes32 grantId = authorizer.grantWithSignature(
            walletScope, terms, 1, _sign(WALLET_KEY, authorizer.hashGrant(walletScope, terms, 1))
        );
        wallet.setSigner(address(0));
        // Written grants hold by the record; a new one can no longer be signed.
        assertTrue(authorizer.holds(grantId));
        bytes memory late = _sign(WALLET_KEY, authorizer.hashGrant(walletScope, terms, 2));
        vm.expectRevert(FHEIFGrantAuthorizer.InvalidSignature.selector);
        authorizer.grantWithSignature(walletScope, terms, 2, late);
    }
}

// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.20;

/// A contract account for tests: it accepts signatures of one key, which it can change or drop.
contract Wallet1271 {
    address public signer;

    constructor(address signer_) {
        signer = signer_;
    }

    function setSigner(address next) external {
        signer = next;
    }

    function isValidSignature(bytes32 digest, bytes calldata signature) external view returns (bytes4) {
        if (signature.length != 65 || signer == address(0)) return 0xffffffff;
        bytes32 r = bytes32(signature[0:32]);
        bytes32 s = bytes32(signature[32:64]);
        uint8 v = uint8(signature[64]);
        return ecrecover(digest, v, r, s) == signer ? bytes4(0x1626ba7e) : bytes4(0xffffffff);
    }

    function call(address target, bytes calldata data) external returns (bytes memory) {
        (bool success, bytes memory result) = target.call(data);
        require(success, "call failed");
        return result;
    }
}

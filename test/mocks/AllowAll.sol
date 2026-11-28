// SPDX-License-Identifier: CC0-1.0
pragma solidity ^0.8.20;

import {IFHEIFAuthorizer} from "../../assets/erc-9999/contracts/interfaces/IFHEIFAuthorizer.sol";

/// An authorizer for tests of identifiers: it says yes to everything.
contract AllowAll is IFHEIFAuthorizer {
    function isAuthorized(bytes32, uint64, address, bytes32, bytes32, bytes32) external pure returns (bool) {
        return true;
    }

    function requiredApprovals(bytes32, uint64, bytes32, bytes32, address) external pure returns (uint256) {
        return 0;
    }
}

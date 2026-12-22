// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title IJuryRecord
/// @notice The one question the identity contract asks the jury contract.
interface IJuryRecord {
    /// @notice True once this seat has no open duty and has missed none.
    function servedCleanly(bytes32 seat) external view returns (bool);
}

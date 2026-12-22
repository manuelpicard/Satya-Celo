// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title IRandomBeacon
/// @notice Public randomness in numbered rounds, for example an adapter that verifies the
///         drand beacon on-chain.
/// @dev Nobody may know or influence the value of a round before it is published. A block
///      hash or `prevrandao` does not meet that bar on a chain with a single sequencer.
interface IRandomBeacon {
    /// @notice The first round that is published strictly after `timestamp`.
    function roundAt(uint256 timestamp) external view returns (uint64 round);

    /// @notice The value of a round, 0 while it is not available yet.
    function randomness(uint64 round) external view returns (bytes32 value);
}

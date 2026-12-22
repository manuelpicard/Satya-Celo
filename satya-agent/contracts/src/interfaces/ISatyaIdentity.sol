// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title ISatyaIdentity
/// @notice What Satya needs to know about people, and nothing more. Satya does not check
///         identity documents itself; an adapter on top of a provider such as Self does.
///
/// @dev People appear in two roles that nobody can link. Under a *name* they make
///      statements and hold Satya. On a *seat* they judge, for one season (a quarter) at a
///      time. The adapter must keep these promises:
///       1. Names and seats are made for Satya only. Neither is a global nullifier, and a
///          wallet is never reported for both.
///       2. One verified human has a small, fixed number of names and at most one seat per
///          season. Every name is a full account, so that number multiplies what a liar
///          can do.
///       3. A name stays the same when its human changes wallets. It is reported for at
///          most one wallet at a time, and still after its proof has expired, so that
///          people can defend themselves.
///       4. The seats of a season are complete before the season begins, and they stay
///          readable afterwards.
interface ISatyaIdentity {
    /// @notice The name under which a wallet makes statements.
    /// @return name 0 if there is none
    /// @return validUntil timestamp up to which the proof behind it counts as fresh
    function nameOf(address wallet) external view returns (bytes32 name, uint64 validUntil);

    /// @notice True if the human behind this name had been here before and did not bring
    ///         the old name along. Otherwise a new name would be the way out of every debt.
    function isRestart(bytes32 name) external view returns (bool);

    /// @notice Until when a name has shown that its human served on a jury seat. The proof
    ///         must be anonymous: it says "one of the seats that served cleanly", not which.
    function servesUntil(bytes32 name) external view returns (uint64);

    /// @notice The season that is running now.
    function seasonNow() external view returns (uint32 season);

    function seatCount(uint32 season) external view returns (uint32 count);

    /// @param index from 0 to `seatCount(season) - 1`
    /// @return seat pseudonym of the seat, different in every season
    /// @return key wallet that votes for it
    function seatAt(uint32 season, uint32 index) external view returns (bytes32 seat, address key);
}

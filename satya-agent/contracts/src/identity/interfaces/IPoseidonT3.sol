// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title IPoseidonT3
/// @notice Poseidon hash of two field elements. Self computes its scopes with this library.
///
///         Celo mainnet 42220:    0xF134707a4C4a3a76b8410fC0294d620A7c341581
///         Celo Sepolia 11142220: 0x0a782f7F9f8Aac6E0bacAF3cD4aA292C3275C6f2
interface IPoseidonT3 {
    function hash(uint256[2] memory input) external pure returns (uint256);
}

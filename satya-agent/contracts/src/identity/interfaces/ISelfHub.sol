// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title ISelfHub
/// @notice The part of Self's IdentityVerificationHubV2 that Satya calls, plus the
///         struct the hub hands back. Checked against selfxyz/self, commit fc48738b.
///
///         Celo mainnet 42220:    0xe57F4773bd9c9d8b6Cd70431117d353298B9f5BF
///         Celo Sepolia 11142220: 0x16ECBA51e18a4a7e61fdC417f0d47AFEeDfbed74
interface ISelfHub {
    struct VerificationConfigV2 {
        bool olderThanEnabled;
        uint256 olderThan;
        bool forbiddenCountriesEnabled;
        uint256[4] forbiddenCountriesListPacked;
        bool[3] ofacEnabled;
    }

    struct GenericDiscloseOutputV2 {
        bytes32 attestationId;
        uint256 userIdentifier;
        uint256 nullifier;
        uint256[4] forbiddenCountriesListPacked;
        string issuingState;
        string[] name;
        string idNumber;
        string nationality;
        string dateOfBirth;
        string gender;
        string expiryDate;
        uint256 olderThan;
        bool[3] ofac;
    }

    /// @notice Stores a verification config. Anyone may call this; the id is a hash of the content.
    function setVerificationConfigV2(VerificationConfigV2 memory config) external returns (bytes32 configId);

    /// @notice Checks a proof and then calls `onVerificationSuccess` on the caller.
    /// @param baseVerificationInput | 1 version | 31 zero | 32 scope | 32 attestationId | 65 signature | proof |
    /// @param userContextData       | 32 configId | 32 destChainId | 32 userIdentifier | user data |
    function verify(bytes calldata baseVerificationInput, bytes calldata userContextData) external;
}

// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ISemaphoreVerifier} from "@semaphore-protocol/contracts/interfaces/ISemaphoreVerifier.sol";
import {ISelfHub} from "../../src/identity/interfaces/ISelfHub.sol";
import {IJuryRecord} from "../../src/identity/interfaces/IJuryRecord.sol";

interface ISelfCallback {
    function onVerificationSuccess(bytes memory output, bytes memory userData) external;
}

/// @dev Stands in for Self's hub. It uses the real byte layout of hub v2.15.0 and the real output
///      struct, but checks no proof: `proof` is simply (secret, disclosed). As in Self's circuit,
///      the nullifier depends on nothing but the person's secret and the scope.
contract MockSelfHub is ISelfHub {
    mapping(bytes32 configId => bool) public knownConfig;

    function setVerificationConfigV2(VerificationConfigV2 memory config) external returns (bytes32 configId) {
        configId = sha256(abi.encode(config));
        knownConfig[configId] = true;
    }

    function verify(bytes calldata base, bytes calldata context) external {
        require(base.length >= 162 && base[0] == 0x02, "format");
        require(knownConfig[bytes32(context[:32])], "config");
        require(uint256(bytes32(context[32:64])) == block.chainid, "chain");
        (uint256 secret, string memory disclosed) = abi.decode(base[161:], (uint256, string));

        GenericDiscloseOutputV2 memory output;
        output.attestationId = bytes32(base[64:96]);
        output.userIdentifier = uint256(bytes32(context[64:96]));
        output.nullifier = nullifierOf(secret, uint256(bytes32(base[32:64])));
        // The real hub returns undisclosed fields as zero bytes of full length.
        output.issuingState = string(new bytes(3));
        output.name = new string[](2);
        output.name[1] = string(new bytes(39));
        output.idNumber = string(new bytes(9));
        output.nationality = bytes(disclosed).length == 0 ? string(new bytes(3)) : disclosed;
        output.dateOfBirth = string(abi.encodePacked(new bytes(2), "-", new bytes(2), "-", new bytes(2)));
        output.gender = string(new bytes(1));
        output.expiryDate = output.dateOfBirth;
        ISelfCallback(msg.sender).onVerificationSuccess(abi.encode(output), context[96:]);
    }

    function nullifierOf(uint256 secret, uint256 scope) public pure returns (uint256) {
        return uint256(keccak256(abi.encode("self nullifier", secret, scope)));
    }
}

contract MockJury is IJuryRecord {
    mapping(bytes32 seat => bool) public servedCleanly;

    function set(bytes32 seat, bool clean) external {
        servedCleanly[seat] = clean;
    }
}

/// @dev Accepts every proof. Only for tests of the rules around the proofs; the proofs themselves
///      are tested with the real verifier in SatyaIdentityProofs.t.sol.
contract AcceptingVerifier is ISemaphoreVerifier {
    function verifyProof(uint256[2] calldata, uint256[2][2] calldata, uint256[2] calldata, uint256[4] calldata, uint256)
        external
        pure
        returns (bool)
    {
        return true;
    }
}

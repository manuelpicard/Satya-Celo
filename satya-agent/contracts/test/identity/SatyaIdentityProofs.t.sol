// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Vm} from "forge-std/Vm.sol";
import {ISemaphore} from "@semaphore-protocol/contracts/interfaces/ISemaphore.sol";
import {ISemaphoreVerifier} from "@semaphore-protocol/contracts/interfaces/ISemaphoreVerifier.sol";
import {SemaphoreVerifier} from "@semaphore-protocol/contracts/base/SemaphoreVerifier.sol";
import {SatyaIdentity} from "../../src/identity/SatyaIdentity.sol";
import {IdentityTestBase} from "./IdentityTestBase.sol";
import {ProofFixtures} from "./ProofFixtures.sol";

/// @dev Real zero-knowledge proofs against the real Semaphore verifier. Only Self is a mock.
///      17 people are admitted in 2027. Alice is the last of them, number 16.
contract SatyaIdentityProofsTest is IdentityTestBase {
    uint256 internal constant SNARK_SCALAR_FIELD =
        21888242871839275222246405745257275088548364400416034343698204186575808495617;
    address internal constant RELAYER = address(0x4E1A);

    bytes32 internal name;

    function setUp() public {
        _deploy(ISemaphoreVerifier(address(new SemaphoreVerifier())), ProofFixtures.IDENTITY, 3);
        uint256[] memory year = ProofFixtures.year2027();
        uint256[] memory once = ProofFixtures.firstRights();
        for (uint256 i; i < 17; i++) {
            _admit(2027, i, year[i]);
            _admit(0, i, once[i]);
        }
        name = identity.nameId(ProofFixtures.createPlace().nullifier);
        vm.startPrank(RELAYER); // Alice never sends a transaction herself.
    }

    function test_oneYearOfAlice() public {
        _createName();
        (bytes32 found, uint64 validUntil) = identity.nameOf(_key("alice name"));
        assertEq(found, name);
        assertEq(validUntil, YEAR_2028 - 1);
        assertFalse(identity.isRestart(name));

        // She loses her key. The same place replaces it, and the old key falls silent.
        identity.changeKey(
            name, 0, _key("alice name, new key"), _accept("alice name, new key", name), ProofFixtures.changeKey()
        );
        (found,) = identity.nameOf(_key("alice name"));
        assertEq(found, 0);
        (found,) = identity.nameOf(_key("alice name, new key"));
        assertEq(found, name);

        // Three jurors for the second quarter, Alice is one of them.
        uint256[] memory jurors = ProofFixtures.jurors();
        _takeSeat("seat 0", jurors[0], ProofFixtures.seat0());
        _takeSeat("seat 1", jurors[1], ProofFixtures.seat1());
        _takeSeat("seat 2", jurors[2], ProofFixtures.seat2());
        assertEq(identity.seatCount(Q2_2027), 3);

        // After the quarter all three are clean. A month later one bonus goes to Alice's name.
        vm.warp(identity.seasonStart(Q2_2027 + 1) + 7 days);
        for (uint32 i; i < 3; i++) {
            (bytes32 seat,) = identity.seatAt(Q2_2027, i);
            jury.set(seat, true);
            identity.settleSeat(Q2_2027, i);
        }
        vm.warp(identity.seasonStart(Q2_2027 + 1) + 30 days);
        identity.claimService(name, Q2_2027, ProofFixtures.claimService());
        assertEq(identity.servesUntil(name), identity.seasonStart(Q2_2027 + 2) + 60 days - 1);

        // In October she is admitted for 2028 with a fresh secret and confirms the name.
        vm.warp(identity.seasonStart(Q1_2027 + 3));
        uint256[] memory next = ProofFixtures.year2028();
        for (uint256 i; i < next.length; i++) {
            _admit(2028, 12 + i, next[i]);
        }
        identity.renewName(
            name,
            2028,
            1,
            _agreeToRenew("alice name, new key", name, ProofFixtures.renew().nullifier),
            ProofFixtures.renew()
        );
        (, validUntil) = identity.nameOf(_key("alice name, new key"));
        assertEq(validUntil, YEAR_2029 - 1);
    }

    function test_nameWithoutFirstRightIsMarked() public {
        bytes32 restarted = identity.nameId(ProofFixtures.restart().nullifier);
        identity.restartName(1, _key("alice restart"), _accept("alice restart", restarted), ProofFixtures.restart());
        assertTrue(identity.isRestart(restarted));
    }

    /// @dev Whatever is written or logged for a name, a seat or a bonus must not repeat anything
    ///      that was public at admission: no commitment and no Self nullifier.
    function test_rolesShareNoValueWithAdmission() public {
        vm.recordLogs();
        vm.record();
        _createName();
        _takeSeat("seat 0", ProofFixtures.jurors()[0], ProofFixtures.seat0());

        (, bytes32[] memory writes) = vm.accesses(address(identity));
        assertGt(writes.length, 0);
        for (uint256 i; i < writes.length; i++) {
            _assertNotFromAdmission(vm.load(address(identity), writes[i]));
            _assertNotFromAdmission(writes[i]);
        }
        Vm.Log[] memory logs = vm.getRecordedLogs();
        assertEq(logs.length, 2);
        for (uint256 i; i < logs.length; i++) {
            for (uint256 j; j < logs[i].topics.length; j++) {
                _assertNotFromAdmission(logs[i].topics[j]);
            }
            for (uint256 j = 32; j <= logs[i].data.length; j += 32) {
                bytes memory data = logs[i].data;
                bytes32 word;
                assembly {
                    word := mload(add(data, j))
                }
                _assertNotFromAdmission(word);
            }
        }
    }

    function test_differentRolesHaveDifferentNullifiers() public pure {
        uint256[5] memory n = [
            ProofFixtures.createPlace().nullifier,
            ProofFixtures.createFirst().nullifier,
            ProofFixtures.restart().nullifier,
            ProofFixtures.seat0().nullifier,
            ProofFixtures.renew().nullifier
        ];
        for (uint256 i; i < 5; i++) {
            for (uint256 j = i + 1; j < 5; j++) {
                assertNotEq(n[i], n[j]);
            }
        }
        // Same place, new statement: this is how a lost key is replaced.
        assertEq(ProofFixtures.createPlace().nullifier, ProofFixtures.changeKey().nullifier);
    }

    /// @dev Semaphore's client would publish depth 1 for the 17th member and thereby name her.
    function test_revealingTreeDepthIsRejected() public {
        ISemaphore.SemaphoreProof memory place = ProofFixtures.createPlace();
        ISemaphore.SemaphoreProof memory first = ProofFixtures.createFirst();
        place.merkleTreeDepth = 1;
        bytes memory consent = _accept("alice name", name);
        vm.expectRevert(SatyaIdentity.WrongTreeDepth.selector);
        identity.createName(0, 0, _key("alice name"), consent, place, first);
    }

    function test_changedProofIsRejected() public {
        ISemaphore.SemaphoreProof memory place = ProofFixtures.createPlace();
        ISemaphore.SemaphoreProof memory first = ProofFixtures.createFirst();
        bytes memory consent = _accept("mallory", name);

        vm.expectRevert(SatyaIdentity.WrongStatement.selector);
        identity.createName(0, 0, _key("mallory"), consent, place, first);

        // Even with a fitting statement the proof itself does not cover the new key.
        uint256 message =
            uint256(keccak256(abi.encode("create name", _key("mallory"), place.nullifier, first.nullifier)));
        place.message = message;
        first.message = message;
        vm.expectRevert(SatyaIdentity.InvalidProof.selector);
        identity.createName(0, 0, _key("mallory"), consent, place, first);
    }

    /// @dev nullifier + field order is the same field element. It must not count as a new right.
    ///      The statement of a seat does not contain the nullifier, so only the verifier can stop this.
    function test_nullifierAliasIsRejected() public {
        uint256 commitment = ProofFixtures.jurors()[0];
        ISemaphore.SemaphoreProof memory place = ProofFixtures.seat0();
        place.nullifier += SNARK_SCALAR_FIELD;
        bytes memory consent = _accept("seat 0", identity.seatId(place.nullifier));
        vm.expectRevert(SatyaIdentity.InvalidProof.selector);
        identity.takeSeat(Q2_2027, _key("seat 0"), consent, commitment, place);
    }

    function test_oldRootWorksForADay() public {
        vm.warp(block.timestamp + 5 days);
        _admit(2027, 99, 99);
        _admit(0, 99, 99);
        vm.warp(block.timestamp + 1 days - 1);
        _createName();
    }

    function test_oldRootExpires() public {
        _admit(2027, 99, 99);
        vm.warp(block.timestamp + 1 days);
        bytes memory consent = _accept("alice restart", identity.nameId(ProofFixtures.restart().nullifier));
        vm.expectRevert(ISemaphore.Semaphore__MerkleTreeRootIsExpired.selector);
        identity.restartName(1, _key("alice restart"), consent, ProofFixtures.restart());
    }

    function _createName() private {
        bytes32 created = identity.createName(
            0,
            0,
            _key("alice name"),
            _accept("alice name", name),
            ProofFixtures.createPlace(),
            ProofFixtures.createFirst()
        );
        assertEq(created, name);
    }

    function _takeSeat(string memory label, uint256 commitment, ISemaphore.SemaphoreProof memory place) private {
        bytes memory consent = _accept(label, identity.seatId(place.nullifier));
        identity.takeSeat(Q2_2027, _key(label), consent, commitment, place);
    }

    function _assertNotFromAdmission(bytes32 value) private view {
        uint256[] memory year = ProofFixtures.year2027();
        uint256[] memory once = ProofFixtures.firstRights();
        for (uint256 i; i < 17; i++) {
            assertNotEq(value, bytes32(year[i]));
            assertNotEq(value, bytes32(once[i]));
            assertNotEq(value, bytes32(hub.nullifierOf(i, identity.selfScope(2027))));
            assertNotEq(value, bytes32(hub.nullifierOf(i, identity.selfScope(0))));
        }
    }
}

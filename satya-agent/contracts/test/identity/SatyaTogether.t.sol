// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {PoseidonT3} from "poseidon-solidity/PoseidonT3.sol";
import {Semaphore} from "@semaphore-protocol/contracts/Semaphore.sol";
import {SatyaIdentity} from "../../src/identity/SatyaIdentity.sol";
import {IJuryRecord} from "../../src/identity/interfaces/IJuryRecord.sol";
import {IPoseidonT3} from "../../src/identity/interfaces/IPoseidonT3.sol";
import {Satya} from "../../src/currency/Satya.sol";
import {SatyaJury} from "../../src/currency/SatyaJury.sol";
import {MockBeacon} from "../mocks/CurrencyMocks.sol";
import {IdentityTestBase} from "./IdentityTestBase.sol";
import {AcceptingVerifier, MockSelfHub} from "./IdentityMocks.sol";

/// @dev Currency, jury and identity contract together, with 120 people. Mocks are left only for
///      Self, for the random beacon and for the zero-knowledge verifier.
contract SatyaTogetherTest is IdentityTestBase {
    uint256 internal constant ALICE = 0;
    uint256 internal constant BOB = 1;
    int256 internal constant ONE = 1e18;
    bytes32 internal constant TEXT = keccak256("a book");

    Satya internal satya;
    SatyaJury internal court;
    MockBeacon internal beacon;

    function setUp() public {
        vm.warp(JAN_15_2027);
        people = 120;
        hub = new MockSelfHub();
        beacon = new MockBeacon();
        semaphore = new Semaphore(new AcceptingVerifier());

        // The currency deploys its jury itself. Both addresses are known before the first of them exists.
        address satyaAddress = vm.computeCreateAddress(address(this), vm.getNonce(address(this)) + 1);
        address juryAddress = vm.computeCreateAddress(satyaAddress, 1);
        identity = new SatyaIdentity(hub, IPoseidonT3(address(PoseidonT3)), semaphore, IJuryRecord(juryAddress), 20);
        satya = new Satya(identity, beacon);
        court = satya.jury();
        assertEq(address(satya), satyaAddress);
        assertEq(address(court), juryAddress);
        assertEq(address(identity.jury()), juryAddress);

        _admitAll(2027);
        _admitAll(0);
        for (uint256 person; person < people; person++) {
            _takeSeat(person, Q2_2027, _seatLabel(person));
        }
    }

    function test_aLieFallsAndServiceCounts() public {
        _create(ALICE, 0, 0, "alice");
        _create(BOB, 0, 0, "bob");
        uint32 alice = _open("alice");
        uint32 bob = _open("bob");
        assertEq(satya.wordOf(alice), 20 * ONE);

        vm.warp(identity.seasonStart(Q2_2027) + 1 days);
        assertTrue(court.isReady());

        // Alice lies with a stake of 40, Bob objects, and 15 of the 120 seats judge.
        vm.prank(_key("alice"));
        uint64 lie = satya.declare(keccak256("sealed"), 40, new uint32[](0));
        _passFirstDay(lie, 40);
        vm.prank(_key("bob"));
        uint64 caseId = satya.challenge(lie, keccak256("evidence"));
        vm.prank(_key("alice"));
        satya.respond(caseId, keccak256("drafts"));
        bytes32[] memory jurors = _juryRefutes(satya.caseOf(caseId).panel, 11);
        satya.settle(caseId);
        assertEq(uint8(satya.statement(lie).status), uint8(Satya.Status.Refuted));
        assertLt(satya.wordOf(alice), 5 * ONE);

        // Four jurors stayed away. Their seats are never settled, all others are.
        vm.warp(identity.seasonStart(Q2_2027 + 1) + 7 days);
        uint256 missed;
        for (uint32 i; i < 120; i++) {
            (bytes32 seat,) = identity.seatAt(Q2_2027, i);
            if (court.servedCleanly(seat)) {
                identity.settleSeat(Q2_2027, i);
            } else {
                missed++;
                vm.expectRevert(SatyaIdentity.NotServedCleanly.selector);
                identity.settleSeat(Q2_2027, i);
            }
        }
        assertEq(jurors.length, 15);
        assertEq(missed, 4);

        // One of the clean jurors is Bob. His name may now grow to a full word.
        vm.warp(identity.seasonStart(Q2_2027 + 1) + 30 days);
        (bytes32 name,) = identity.nameOf(_key("bob"));
        identity.claimService(name, Q2_2027, _serviceProof(BOB, Q2_2027, name));
        vm.prank(_key("bob"));
        satya.noteService();
        assertEq(satya.account(bob).servesUntil, identity.servesUntil(name));
        vm.warp(satya.account(bob).servesUntil);
        assertGt(satya.wordOf(bob), 50 * ONE);
    }

    /// @dev Alice drops her two names at new year. The way back starts a year below zero.
    function test_newYearIsNoWayOut() public {
        _create(ALICE, 0, 0, "alice");
        _create(ALICE, 1, 1, "alice too");
        _open("alice");
        _open("alice too");

        vm.warp(YEAR_2028);
        _admitAll(2028);
        vm.prank(_key("alice"));
        vm.expectRevert(Satya.NoFreshHumanProof.selector);
        satya.declare(keccak256("sealed"), 1, new uint32[](0));

        _restart(ALICE, 0, "alice again");
        uint32 again = _open("alice again");
        assertEq(satya.wordOf(again), -100 * ONE);
        vm.warp(block.timestamp + 50 weeks);
        assertEq(satya.wordOf(again), 0);
    }

    function _open(string memory label) private returns (uint32) {
        vm.prank(_key(label));
        return satya.openAccount();
    }

    function _seatLabel(uint256 person) private pure returns (string memory) {
        return string.concat("seat ", vm.toString(person));
    }

    function _passFirstDay(uint64 id, uint256 stake) private {
        bytes32 seed = keccak256("lot");
        while (satya.isPicked(seed, id, stake)) seed = keccak256(abi.encode(seed));
        uint256 due = satya.statement(id).at + satya.COOLING_OFF();
        beacon.force(beacon.roundAt(due + satya.BEACON_DELAY()), seed);
        vm.warp(due + 2 minutes);
        satya.drawLot(id);
    }

    function _juryRefutes(uint64 panel, uint256 votes) private returns (bytes32[] memory jurors) {
        vm.warp(block.timestamp + 2 minutes);
        assertTrue(court.draw(panel, 10_000));
        jurors = court.panelInfo(panel).jurors;
        for (uint256 i; i < votes; i++) {
            bytes32 sealedVote = court.sealVote(panel, jurors[i], SatyaJury.Vote.Refuted, bytes32(i));
            address key = court.keyOf(panel, jurors[i]);
            vm.prank(key);
            court.commitVote(panel, jurors[i], sealedVote);
        }
        vm.warp(block.timestamp + court.VOTE_TIME());
        for (uint256 i; i < votes; i++) {
            court.revealVote(panel, jurors[i], SatyaJury.Vote.Refuted, bytes32(i));
        }
        vm.warp(block.timestamp + court.REVEAL_TIME());
    }
}

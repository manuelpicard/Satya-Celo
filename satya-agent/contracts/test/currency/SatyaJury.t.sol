// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {SatyaJury} from "../../src/currency/SatyaJury.sol";
import {SatyaTestBase} from "./SatyaTestBase.sol";

/// @dev Draws, votes and what a season of service leaves behind. The test contract plays the
///      court through `vm.prank`.
contract SatyaJuryTest is SatyaTestBase {
    // ---------------------------------------------------------------- draw

    function test_onlyTheCourtSummonsAndDismisses() public {
        vm.expectRevert(SatyaJury.NotTheCourt.selector);
        jury.summon(15, 10, 10, 0);
        uint64 id = _summon(15, 10, 10, 0);
        vm.expectRevert(SatyaJury.NotTheCourt.selector);
        jury.dismiss(id);
    }

    function test_aSeasonNeedsAHundredSeats() public {
        identity.setSeats(100);
        assertTrue(jury.isReady());
        identity.setSeats(99);
        assertFalse(jury.isReady());
    }

    function test_fifteenDifferentSeats() public {
        uint64 id = _summon(15, 10, 10, 0);
        skip(2 minutes);
        // forty different draws, so that a missing rule could not hide behind luck
        for (uint256 n; n < 40; ++n) {
            uint256 snapshot = vm.snapshotState();
            beacon.setSalt(bytes32(n));
            assertTrue(jury.draw(id, 1000));
            bytes32[] memory jurors = jury.panelInfo(id).jurors;
            assertEq(jurors.length, 15);
            for (uint256 i; i < 15; ++i) {
                for (uint256 k = i + 1; k < 15; ++k) {
                    assertTrue(jurors[i] != jurors[k]);
                }
            }
            vm.revertToState(snapshot);
        }
    }

    /// @dev Every seat has the same chance. There is no balance that could change it.
    function test_everySeatHasTheSameChance() public {
        uint256[] memory hits = new uint256[](SEATS);
        uint64 id = _summon(15, 10, 10, 0);
        skip(2 minutes);
        for (uint256 n; n < 400; ++n) {
            uint256 snapshot = vm.snapshotState();
            beacon.setSalt(bytes32(n));
            jury.draw(id, 1000);
            bytes32[] memory jurors = jury.panelInfo(id).jurors;
            for (uint256 i; i < 15; ++i) {
                ++hits[_indexOf(id, jurors[i])];
            }
            vm.revertToState(snapshot);
        }
        // 400 * 15 / 120 = 50 expected, standard deviation about 6.6
        for (uint256 i; i < SEATS; ++i) {
            assertApproxEqAbs(hits[i], 50, 28);
        }
    }

    function test_nobodyKnowsTheJuryWhenItIsSummoned() public {
        uint64 id = _summon(15, 10, 10, 0);
        vm.expectRevert(SatyaJury.BeaconPending.selector);
        jury.draw(id, 1000);
        skip(1 minutes - 1);
        vm.expectRevert(SatyaJury.BeaconPending.selector);
        jury.draw(id, 1000);
        skip(1 minutes);
        assertTrue(jury.draw(id, 1000));
        vm.expectRevert(SatyaJury.AlreadySeated.selector);
        jury.draw(id, 1000);
    }

    function test_drawingInSmallStepsGivesTheSameJury() public {
        uint64 id = _summon(15, 10, 10, 0);
        skip(2 minutes);
        uint256 snapshot = vm.snapshotState();
        jury.draw(id, 1000);
        bytes32 atOnce = keccak256(abi.encode(jury.panelInfo(id).jurors));
        vm.revertToState(snapshot);
        while (!jury.draw(id, 1)) {}
        assertEq(keccak256(abi.encode(jury.panelInfo(id).jurors)), atOnce);
    }

    /// @dev Seats added after the summons change nothing, even if an adapter allowed it.
    function test_theListOfSeatsIsFixedByTheSummons() public {
        uint64 id = _summon(15, 10, 10, 0);
        identity.setSeats(100_000);
        skip(2 minutes);
        jury.draw(id, 1000);
        bytes32[] memory jurors = jury.panelInfo(id).jurors;
        for (uint256 i; i < 15; ++i) {
            assertLt(_indexOf(id, jurors[i]), SEATS);
        }
    }

    function test_secondPanelIsMadeOfOtherPeople() public {
        uint64 first = _summon(15, 16, 10, 0);
        skip(2 minutes);
        jury.draw(first, 1000);
        uint64 second = _summon(15, 10, 10, first);
        skip(2 minutes);
        bytes32[] memory a = jury.panelInfo(first).jurors;
        for (uint256 n; n < 10; ++n) {
            uint256 snapshot = vm.snapshotState();
            beacon.setSalt(bytes32(n));
            assertTrue(jury.draw(second, 1000));
            bytes32[] memory b = jury.panelInfo(second).jurors;
            for (uint256 i; i < a.length; ++i) {
                for (uint256 k; k < b.length; ++k) {
                    assertTrue(a[i] != b[k]);
                }
            }
            vm.revertToState(snapshot);
        }
    }

    function test_tooFewSeatsMeansNoJury() public {
        identity.setSeats(14);
        uint64 id = _summon(15, 10, 10, 0);
        skip(2 minutes);
        assertFalse(jury.draw(id, 10_000));
        assertEq(uint8(jury.panelInfo(id).verdict), uint8(SatyaJury.Verdict.NoJury));
        assertEq(uint8(jury.conclude(id)), uint8(SatyaJury.Verdict.NoJury));
        bytes32 drawn = jury.panelInfo(id).jurors[0];
        assertTrue(jury.servedCleanly(drawn), "nobody is blamed for a jury that never sat");
    }

    function test_deadBeaconEndsWithoutAJury() public {
        beacon.setSilent(true);
        uint64 id = _summon(15, 10, 10, 0);
        skip(30 days - 1);
        vm.expectRevert(SatyaJury.TooEarly.selector);
        jury.conclude(id);
        skip(1);
        assertEq(uint8(jury.conclude(id)), uint8(SatyaJury.Verdict.NoJury));
    }

    function test_aDismissedJuryCannotBeDrawn() public {
        uint64 id = _summon(15, 10, 10, 0);
        assertFalse(jury.isSeated(id));
        vm.prank(address(satya));
        jury.dismiss(id);
        assertTrue(jury.isSeated(id));
        skip(2 minutes);
        vm.expectRevert(SatyaJury.PanelClosed.selector);
        jury.draw(id, 1000);
    }

    function test_aSeatedJuryCannotBeSentHome() public {
        uint64 id = _summon(15, 10, 10, 0);
        skip(2 minutes);
        jury.draw(id, 1000);
        vm.prank(address(satya));
        vm.expectRevert(SatyaJury.AlreadySeated.selector);
        jury.dismiss(id);
    }

    // --------------------------------------------------------------- votes

    function test_oneSeatOneVoteAndOnlyInTime() public {
        uint64 id = _summon(15, 10, 10, 0);
        (bytes32 anySeat,) = identity.seatAt(identity.seasonNow(), 0);
        vm.expectRevert(SatyaJury.TooEarly.selector);
        jury.commitVote(id, anySeat, "x");
        skip(2 minutes);
        jury.draw(id, 1000);
        bytes32 seat = jury.panelInfo(id).jurors[0];
        address key = jury.keyOf(id, seat);
        bytes32 sealedVote = jury.sealVote(id, seat, SatyaJury.Vote.Refuted, "salt");

        (bytes32 outsider, address outsiderKey) = _notDrawn(id);
        vm.prank(outsiderKey);
        vm.expectRevert(SatyaJury.NotCalled.selector);
        jury.commitVote(id, outsider, sealedVote);
        vm.prank(outsiderKey);
        vm.expectRevert(SatyaJury.NotYourSeat.selector);
        jury.commitVote(id, seat, sealedVote);

        vm.startPrank(key);
        vm.expectRevert(SatyaJury.InvalidVote.selector);
        jury.commitVote(id, seat, 0);
        jury.commitVote(id, seat, sealedVote);
        vm.expectRevert(SatyaJury.AlreadyVoted.selector);
        jury.commitVote(id, seat, sealedVote);
        vm.stopPrank();

        vm.expectRevert(SatyaJury.TooEarly.selector);
        jury.revealVote(id, seat, SatyaJury.Vote.Refuted, "salt");
        skip(4 days);
        bytes32 late = jury.panelInfo(id).jurors[1];
        vm.prank(jury.keyOf(id, late));
        vm.expectRevert(SatyaJury.TooLate.selector);
        jury.commitVote(id, late, sealedVote);
        vm.expectRevert(SatyaJury.InvalidVote.selector);
        jury.revealVote(id, seat, SatyaJury.Vote.Upheld, "salt");
        jury.revealVote(id, seat, SatyaJury.Vote.Refuted, "salt");
        vm.expectRevert(SatyaJury.NotCalled.selector);
        jury.revealVote(id, seat, SatyaJury.Vote.Refuted, "salt");
        vm.expectRevert(SatyaJury.TooEarly.selector);
        jury.conclude(id);
        skip(3 days);
        jury.conclude(id);
        vm.expectRevert(SatyaJury.PanelClosed.selector);
        jury.revealVote(id, seat, SatyaJury.Vote.Refuted, "salt");
        assertEq(jury.panelInfo(id).votesRefuted, 1);
    }

    function test_aVoteCannotBeOpenedAfterTheRevealTime() public {
        uint64 id = _summon(15, 10, 10, 0);
        skip(2 minutes);
        jury.draw(id, 1000);
        bytes32 seat = jury.panelInfo(id).jurors[0];
        bytes32 sealedVote = jury.sealVote(id, seat, SatyaJury.Vote.Refuted, "salt");
        vm.prank(jury.keyOf(id, seat));
        jury.commitVote(id, seat, sealedVote);
        skip(7 days);
        vm.expectRevert(SatyaJury.TooLate.selector);
        jury.revealVote(id, seat, SatyaJury.Vote.Refuted, "salt");
    }

    function test_noVoteWithoutASealAndNoEmptyVote() public {
        uint64 id = _summon(15, 10, 10, 0);
        skip(2 minutes);
        jury.draw(id, 1000);
        bytes32 seat = jury.panelInfo(id).jurors[0];
        bytes32 empty = jury.sealVote(id, seat, SatyaJury.Vote.None, "salt");
        vm.prank(jury.keyOf(id, seat));
        jury.commitVote(id, seat, empty);
        skip(4 days);
        vm.expectRevert(SatyaJury.InvalidVote.selector);
        jury.revealVote(id, seat, SatyaJury.Vote.None, "salt");
        bytes32 silent = jury.panelInfo(id).jurors[1];
        vm.expectRevert(SatyaJury.InvalidVote.selector);
        jury.revealVote(id, silent, SatyaJury.Vote.Refuted, "salt");
    }

    function test_verdictsNeedTenOfFifteen() public {
        assertEq(uint8(_verdict(10, 5, 0)), uint8(SatyaJury.Verdict.Refuted));
        assertEq(uint8(_verdict(9, 6, 0)), uint8(SatyaJury.Verdict.Undecided));
        assertEq(uint8(_verdict(5, 10, 0)), uint8(SatyaJury.Verdict.Upheld));
        assertEq(uint8(_verdict(0, 9, 6)), uint8(SatyaJury.Verdict.Undecided));
        assertEq(uint8(_verdict(0, 0, 15)), uint8(SatyaJury.Verdict.Undecided));
        assertEq(uint8(_verdict(0, 0, 10)), uint8(SatyaJury.Verdict.Undecided));
        assertEq(uint8(_verdict(4, 5, 0)), uint8(SatyaJury.Verdict.NoJury));
    }

    // ------------------------------------------------------------- service

    function test_whoeverMissesAJuryDidNotServeCleanly() public {
        uint64 id = _summon(15, 10, 10, 0);
        skip(2 minutes);
        jury.draw(id, 1000);
        bytes32 absent = jury.panelInfo(id).jurors[0];
        (bytes32 neverDrawn,) = _notDrawn(id);
        assertFalse(jury.servedCleanly(absent), "a duty is open");
        assertTrue(jury.servedCleanly(neverDrawn), "being available is service");
        skip(7 days);
        jury.conclude(id);
        assertFalse(jury.servedCleanly(absent));
        (uint32 called, uint32 served, uint32 missed) = jury.recordOf(absent);
        assertEq(called, 1);
        assertEq(served, 0);
        assertEq(missed, 1);
    }

    function test_voteCountsAsService() public {
        uint64 id = _summon(15, 10, 10, 0);
        _panelVotes(id, 14, 0, 0);
        jury.conclude(id);
        bytes32[] memory jurors = jury.panelInfo(id).jurors;
        assertTrue(jury.servedCleanly(jurors[0]));
        assertFalse(jury.servedCleanly(jurors[14]));
    }

    /// @dev An empty chair helps nobody, so it is not offered twice in a season.
    function test_whoeverMissedIsNotDrawnAgain() public {
        identity.setSeats(30);
        uint64 id = _summon(15, 10, 10, 0);
        skip(2 minutes);
        jury.draw(id, 1000);
        bytes32[] memory absent = jury.panelInfo(id).jurors;
        skip(7 days);
        jury.conclude(id);
        uint64 next = _summon(15, 10, 10, 0);
        skip(2 minutes);
        assertTrue(jury.draw(next, 1000));
        bytes32[] memory jurors = jury.panelInfo(next).jurors;
        for (uint256 i; i < 15; ++i) {
            for (uint256 k; k < 15; ++k) {
                assertTrue(jurors[i] != absent[k]);
            }
        }
    }

    function test_everySeasonStartsClean() public {
        uint64 id = _summon(15, 10, 10, 0);
        skip(2 minutes);
        jury.draw(id, 1000);
        uint32 index = uint32(_indexOf(id, jury.panelInfo(id).jurors[0]));
        skip(identity.SEASON());
        jury.conclude(id);
        (bytes32 seat,) = identity.seatAt(identity.seasonNow(), index);
        assertTrue(jury.servedCleanly(seat));
    }

    function test_unknownPanel() public {
        vm.expectRevert(SatyaJury.UnknownPanel.selector);
        jury.draw(99, 1);
        vm.expectRevert(SatyaJury.UnknownPanel.selector);
        jury.conclude(99);
    }

    // ------------------------------------------------------------- helpers

    function _summon(uint8 size, uint8 toRefute, uint8 toUphold, uint64 notAgain) private returns (uint64) {
        vm.prank(address(satya));
        return jury.summon(size, toRefute, toUphold, notAgain);
    }

    function _verdict(uint256 refuted, uint256 upheld, uint256 undecided) private returns (SatyaJury.Verdict) {
        uint64 id = _summon(15, 10, 10, 0);
        _panelVotes(id, refuted, upheld, undecided);
        return jury.conclude(id);
    }

    function _indexOf(uint64 id, bytes32 seat) private view returns (uint256) {
        return uint160(jury.keyOf(id, seat)) - uint160(0x5EA70000);
    }

    function _notDrawn(uint64 id) private view returns (bytes32 seat, address key) {
        uint32 season = jury.panelInfo(id).season;
        for (uint32 i; i < SEATS; ++i) {
            (seat, key) = identity.seatAt(season, i);
            if (jury.dutyOf(id, seat) == SatyaJury.Duty.None) return (seat, key);
        }
    }
}

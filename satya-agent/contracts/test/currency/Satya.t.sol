// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Satya} from "../../src/currency/Satya.sol";
import {ISatyaIdentity} from "../../src/interfaces/ISatyaIdentity.sol";
import {IRandomBeacon} from "../../src/interfaces/IRandomBeacon.sol";
import {SatyaTestBase} from "./SatyaTestBase.sol";

/// @dev The currency itself: who gets it, how it grows, that it cannot change hands.
contract SatyaAccountTest is SatyaTestBase {
    function test_constructorNeedsBothSources() public {
        vm.expectRevert(Satya.InvalidConfig.selector);
        new Satya(ISatyaIdentity(address(0)), beacon);
        vm.expectRevert(Satya.InvalidConfig.selector);
        new Satya(identity, IRandomBeacon(address(0)));
    }

    function test_newAccountStartsWithTwenty() public {
        _prove(200);
        vm.prank(_wallet(200));
        uint32 id = satya.openAccount();
        assertEq(satya.wordOf(id), 20 * ONE);
        assertEq(satya.balanceOf(_wallet(200)), 20e18);
    }

    function test_noAccountWithoutAHuman() public {
        vm.prank(address(0xB07));
        vm.expectRevert(Satya.NoFreshHumanProof.selector);
        satya.openAccount();
    }

    function test_noAccountWithAnExpiredProof() public {
        identity.proveName(_wallet(200), _name(200), uint64(block.timestamp - 1));
        vm.prank(_wallet(200));
        vm.expectRevert(Satya.NoFreshHumanProof.selector);
        satya.openAccount();
    }

    function test_oneAccountPerNameEvenWithManyWallets() public {
        identity.proveName(address(0xA2), _name(ALICE), type(uint64).max);
        vm.prank(address(0xA2));
        vm.expectRevert(abi.encodeWithSelector(Satya.AlreadyOpen.selector, ALICE));
        satya.openAccount();
    }

    /// @dev A new name must not be the way out of a debt.
    function test_comingBackUnderANewNameStartsAtTheBottom() public {
        _prove(200);
        identity.setRestart(_name(200));
        vm.prank(_wallet(200));
        uint32 id = satya.openAccount();
        assertTrue(satya.account(id).restarted);
        assertEq(satya.wordOf(id), -100 * ONE);
        assertEq(satya.balanceOf(_wallet(200)), 0);
        skip(50 weeks);
        assertEq(satya.wordOf(id), 0);
        skip(25 weeks);
        assertEq(satya.wordOf(id), 50 * ONE);
        assertFalse(satya.account(ALICE).restarted);
    }

    function test_growsTwoAWeekUpToHalfAWord() public {
        _prove(200);
        vm.prank(_wallet(200));
        uint32 id = satya.openAccount();
        skip(1 weeks);
        assertEq(satya.wordOf(id), 22 * ONE);
        skip(14 weeks);
        assertEq(satya.wordOf(id), 50 * ONE);
        skip(520 weeks);
        assertEq(satya.wordOf(id), 50 * ONE);
    }

    function test_juryServiceLeadsToAFullWordAndNotFurther() public {
        _serve(ALICE);
        skip(10 weeks);
        assertEq(satya.wordOf(ALICE), 70 * ONE);
        skip(15 weeks);
        assertEq(satya.wordOf(ALICE), 100 * ONE);
        _serve(ALICE);
        skip(26 weeks);
        assertEq(satya.wordOf(ALICE), 100 * ONE);
    }

    function test_withoutServiceAFullWordDriftsBackToHalf() public {
        _serve(ALICE);
        vm.warp(satya.account(ALICE).servesUntil);
        assertEq(satya.wordOf(ALICE), 100 * ONE);
        skip(10 weeks);
        assertEq(satya.wordOf(ALICE), 80 * ONE);
        skip(100 weeks);
        assertEq(satya.wordOf(ALICE), 50 * ONE);
    }

    /// @dev Service counts from the day it is shown. Nobody can catch up on years at once.
    function test_serviceDoesNotCountBackwards() public {
        skip(100 weeks);
        _serve(ALICE);
        assertEq(satya.wordOf(ALICE), 50 * ONE);
    }

    function test_serviceMustBeShownAndRenewed() public {
        vm.prank(_wallet(ALICE));
        vm.expectRevert(Satya.NotServing.selector);
        satya.noteService();

        identity.proveService(_name(ALICE), type(uint64).max);
        vm.prank(_wallet(ALICE));
        satya.noteService();
        assertEq(satya.account(ALICE).servesUntil, block.timestamp + 183 days, "never open-ended");
    }

    /// @dev Not "transfers are blocked" but "there is no such function".
    function test_thereIsNoWayToSendSatya() public {
        address a = _wallet(1);
        address b = _wallet(2);
        bytes[7] memory calls = [
            abi.encodeWithSignature("transfer(address,uint256)", b, 1),
            abi.encodeWithSignature("transferFrom(address,address,uint256)", a, b, 1),
            abi.encodeWithSignature("approve(address,uint256)", b, 1),
            abi.encodeWithSignature(
                "permit(address,address,uint256,uint256,uint8,bytes32,bytes32)", a, b, 1, 1, 0, 0, 0
            ),
            abi.encodeWithSignature("mint(address,uint256)", a, 1),
            abi.encodeWithSignature("burn(uint256)", 1),
            abi.encodeWithSignature("owner()")
        ];
        for (uint256 i; i < calls.length; ++i) {
            vm.prank(a);
            (bool ok,) = address(satya).call(calls[i]);
            assertFalse(ok);
        }
        vm.deal(a, 1 ether);
        vm.prank(a);
        (bool paid,) = address(satya).call{value: 1}("");
        assertFalse(paid, "Satya cannot be bought");
    }

    function test_aNewWalletKeepsBalanceDebtAndRecord() public {
        _getRefuted(ALICE, 40, BOB);
        int256 before = satya.wordOf(ALICE);
        address fresh = address(0xF4E54);
        identity.proveName(fresh, _name(ALICE), type(uint64).max);

        assertEq(satya.accountOf(_name(ALICE)), ALICE);
        assertEq(satya.wordOf(ALICE), before);
        assertEq(satya.account(ALICE).refuted, 1);
        assertEq(int256(satya.balanceOf(fresh)), before);
        assertEq(satya.balanceOf(_wallet(ALICE)), 0);
        bytes32 commitment = satya.commitmentOf(_opening(1));
        vm.prank(fresh);
        satya.declare(commitment, 1, _none());
        vm.prank(_wallet(ALICE));
        vm.expectRevert(Satya.NoFreshHumanProof.selector);
        satya.declare(commitment, 1, _none());
        vm.prank(_wallet(ALICE));
        vm.expectRevert(Satya.NoAccount.selector);
        satya.noteService();
    }

    /// @dev Whoever buys an account cannot keep it: the human takes it back.
    function test_soldAccountCanAlwaysBeTakenBack() public {
        address buyer = address(0xB44E4);
        identity.proveName(buyer, _name(ALICE), type(uint64).max);
        assertEq(satya.balanceOf(buyer), 50e18);
        _prove(ALICE);
        assertEq(satya.balanceOf(buyer), 0);
        assertEq(satya.balanceOf(_wallet(ALICE)), 50e18);
    }

    function test_nothingWorksWithoutAnAccount() public {
        _prove(200);
        bytes32 commitment = satya.commitmentOf(_opening(1));
        vm.startPrank(_wallet(200));
        vm.expectRevert(Satya.NoAccount.selector);
        satya.declare(commitment, 1, _none());
        vm.expectRevert(Satya.NoAccount.selector);
        satya.noteService();
        vm.stopPrank();
        assertEq(satya.balanceOf(_wallet(200)), 0);
        assertEq(satya.balanceOf(address(0xB07)), 0);
    }

    function test_noNewWeightWithAnExpiredProof() public {
        identity.proveName(_wallet(ALICE), _name(ALICE), uint64(block.timestamp + 1 days));
        skip(2 days);
        bytes32 commitment = satya.commitmentOf(_opening(1));
        vm.prank(_wallet(ALICE));
        vm.expectRevert(Satya.NoFreshHumanProof.selector);
        satya.declare(commitment, 1, _none());
    }

    /// @dev The wallet now belongs to another name: it must not speak for the old account.
    function test_noSpeakingForAnotherName() public {
        identity.proveName(_wallet(ALICE), _name(200), type(uint64).max);
        bytes32 commitment = satya.commitmentOf(_opening(1));
        vm.prank(_wallet(ALICE));
        vm.expectRevert(Satya.NoAccount.selector);
        satya.declare(commitment, 1, _none());
    }

    function test_maxSupplyIsAHundredPerAccount() public view {
        assertEq(satya.maxSupply(), uint256(NAMES) * 100e18);
    }

    function test_unknownWalletHasNothing() public view {
        assertEq(satya.balanceOf(address(0xDEAD)), 0);
        assertEq(satya.wordOf(9999), 0);
    }
}

/// @dev Putting Satya behind a statement, backing, correcting oneself.
contract SatyaStatementTest is SatyaTestBase {
    function test_declareBindsTheStakeForThirtyDays() public {
        uint64 id = _declare(ALICE, 30);
        assertEq(satya.wordOf(ALICE), 50 * ONE, "bound, not spent");
        assertEq(satya.freeOf(ALICE), 20 * ONE);
        assertEq(satya.balanceOf(_wallet(ALICE)), 20e18);

        skip(30 days - 1);
        vm.expectRevert(Satya.StillBound.selector);
        satya.release(id);
        skip(1);
        satya.release(id);
        assertEq(satya.freeOf(ALICE), 50 * ONE);
        vm.expectRevert(Satya.AlreadyReleased.selector);
        satya.release(id);
    }

    /// @dev Whoever seals everything seals nothing.
    function test_aWordCannotBeSpreadOverMoreThanItIs() public {
        _declare(ALICE, 30);
        _declare(ALICE, 20);
        bytes32 commitment = satya.commitmentOf(_opening(1));
        vm.prank(_wallet(ALICE));
        vm.expectRevert(Satya.NotEnoughFree.selector);
        satya.declare(commitment, 1, _none());
    }

    function test_stakeMustBeBetweenOneAndAFullWord() public {
        bytes32 commitment = satya.commitmentOf(_opening(1));
        vm.startPrank(_wallet(ALICE));
        vm.expectRevert(Satya.BadStake.selector);
        satya.declare(commitment, 0, _none());
        vm.expectRevert(Satya.BadStake.selector);
        satya.declare(commitment, 101, _none());
        vm.expectRevert(Satya.EmptyCommitment.selector);
        satya.declare(0, 1, _none());
        vm.expectRevert(Satya.TooManyBackers.selector);
        satya.declare(commitment, 1, new uint32[](11));
        vm.stopPrank();
    }

    /// @dev The same content with another salt looks unrelated. Nothing on-chain says so.
    function test_onlyASaltedCommitmentGoesOnChain() public {
        Satya.Opening memory a = _opening(1);
        Satya.Opening memory b = Satya.Opening({contentHash: a.contentHash, kind: a.kind, salt: "another"});
        assertTrue(satya.commitmentOf(a) != satya.commitmentOf(b));
        bytes32 commitment = satya.commitmentOf(a);
        vm.recordLogs();
        vm.prank(_wallet(ALICE));
        uint64 id = satya.declare(commitment, 1, _none());
        assertEq(satya.statement(id).commitment, commitment);
        bytes memory data = vm.getRecordedLogs()[0].data;
        (, bytes32 logged) = abi.decode(data, (uint8, bytes32));
        assertEq(logged, commitment);
        assertTrue(logged != a.contentHash);
    }

    function test_invitedPersonCanBackOnTheFirstDay() public {
        uint64 id = _declareWith(ALICE, 10, _invite(BOB));
        vm.prank(_wallet(CAROL));
        vm.expectRevert(Satya.NotInvited.selector);
        satya.back(id, 5);

        vm.prank(_wallet(BOB));
        satya.back(id, 25);
        assertEq(satya.statement(id).backed, 25);
        assertEq(satya.freeOf(BOB), 25 * ONE);

        vm.prank(_wallet(BOB));
        vm.expectRevert(Satya.InvolvedYourself.selector);
        satya.back(id, 1);
        vm.prank(_wallet(ALICE));
        vm.expectRevert(Satya.InvolvedYourself.selector);
        satya.back(id, 1);
    }

    function test_backingAfterTheFirstDayIsTooLate() public {
        uint64 id = _declareWith(ALICE, 10, _invite(BOB));
        skip(1 days);
        vm.prank(_wallet(BOB));
        vm.expectRevert(Satya.TooLate.selector);
        satya.back(id, 5);
    }

    /// @dev Otherwise an author could silence critics by "inviting" them.
    function test_anInvitationAloneDoesNotSilenceAnyone() public {
        uint64 id = _declareWith(ALICE, 10, _invite(BOB));
        _passFirstDay(id, false);
        _challenge(BOB, id);
    }

    function test_correctingOneselfIsFreeButStaysVisibleAndBound() public {
        uint64 id = _declare(ALICE, 30);
        vm.prank(_wallet(ALICE));
        satya.withdraw(id);
        _expectStatus(id, Satya.Status.Withdrawn);
        assertEq(satya.account(ALICE).withdrawn, 1);
        assertEq(satya.wordOf(ALICE), 50 * ONE);
        assertEq(satya.freeOf(ALICE), 20 * ONE, "no recycling of the stake");
        skip(30 days);
        satya.release(id);
        assertEq(satya.freeOf(ALICE), 50 * ONE);
    }

    function test_onlyTheAuthorWithdraws() public {
        uint64 id = _declare(ALICE, 30);
        vm.prank(_wallet(BOB));
        vm.expectRevert(Satya.NotYourStatement.selector);
        satya.withdraw(id);
    }

    function test_backerCanStepBackBeforeAnyoneObjects() public {
        uint64 id = _declareWith(ALICE, 10, _invite(BOB));
        vm.prank(_wallet(BOB));
        satya.back(id, 25);
        vm.prank(_wallet(CAROL));
        vm.expectRevert(Satya.NotBacking.selector);
        satya.takeBack(id);
        vm.prank(_wallet(BOB));
        satya.takeBack(id);
        assertEq(satya.statement(id).backed, 0);

        _passFirstDay(id, false);
        uint64 caseId = _challenge(CAROL, id);
        _respond(caseId);
        _juryVotes(caseId, 10, 0, 5);
        assertEq(satya.wordOf(BOB), 50 * ONE, "stepped back in time");
        assertEq(satya.freeOf(BOB), 50 * ONE);
        assertEq(satya.wordOf(ALICE), 40 * ONE);
    }

    function test_unknownStatement() public {
        vm.expectRevert(Satya.UnknownStatement.selector);
        satya.release(77);
        vm.expectRevert(Satya.UnknownStatement.selector);
        satya.drawLot(77);
    }
}

/// @dev Reviews by lot: every bound Satya is one lot out of 500.
contract SatyaLotTest is SatyaTestBase {
    function test_chanceGrowsWithTheStake() public view {
        uint256 small;
        uint256 large;
        for (uint256 i; i < 20_000; ++i) {
            bytes32 seed = keccak256(abi.encode(i));
            if (satya.isPicked(seed, 7, 10)) ++small;
            if (satya.isPicked(seed, 7, 100)) ++large;
        }
        assertApproxEqAbs(small, 400, 80, "10 Satya: 2 percent");
        assertApproxEqAbs(large, 4000, 250, "100 Satya: 20 percent");
        assertTrue(satya.isPicked(keccak256("x"), 7, 500), "500 Satya: always");
    }

    /// @dev Splitting a lie does not lower the expected number of reviews per Satya.
    function test_splittingAStakeDoesNotHelp() public view {
        uint256 whole;
        uint256 split;
        for (uint256 i; i < 10_000; ++i) {
            bytes32 seed = keccak256(abi.encode(i));
            if (satya.isPicked(seed, 1, 100)) ++whole;
            for (uint64 part = 2; part < 12; ++part) {
                if (satya.isPicked(seed, part, 10)) ++split;
            }
        }
        assertApproxEqRel(whole, split, 0.1e18);
    }

    function test_backersRaiseTheChanceOfAReview() public {
        uint64 id = _declareWith(ALICE, 10, _invite(BOB));
        vm.prank(_wallet(BOB));
        satya.back(id, 50);
        bytes32 seed = keccak256("only with the backer");
        while (satya.isPicked(seed, id, 10) || !satya.isPicked(seed, id, 60)) seed = keccak256(abi.encode(seed));
        beacon.force(beacon.roundAt(block.timestamp + 1 days + satya.BEACON_DELAY()), seed);
        skip(1 days + 2 minutes);
        assertTrue(satya.drawLot(id));
    }

    function test_lotIsReadAfterTheFirstDayAndOnlyOnce() public {
        uint64 id = _declare(ALICE, 10);
        vm.expectRevert(Satya.TooEarly.selector);
        satya.drawLot(id);
        skip(1 days);
        vm.expectRevert(Satya.BeaconPending.selector);
        satya.drawLot(id);
        _passFirstDay(id, false);
        vm.expectRevert(Satya.LotAlreadyDrawn.selector);
        satya.drawLot(id);
    }

    function test_lotLapsesWithTheThirtyDays() public {
        uint64 id = _declare(ALICE, 10);
        skip(30 days);
        vm.expectRevert(Satya.TooLate.selector);
        satya.drawLot(id);
        vm.prank(_wallet(ALICE));
        satya.withdraw(id);
    }

    function test_fallenLotMustBeReadBeforeSteppingBack() public {
        uint64 id = _declareWith(ALICE, 10, _invite(BOB));
        vm.prank(_wallet(BOB));
        satya.back(id, 5);
        skip(1 days);
        vm.prank(_wallet(ALICE));
        vm.expectRevert(Satya.DrawLotFirst.selector);
        satya.withdraw(id);
        vm.prank(_wallet(BOB));
        vm.expectRevert(Satya.DrawLotFirst.selector);
        satya.takeBack(id);

        _passFirstDay(id, true);
        vm.prank(_wallet(ALICE));
        vm.expectRevert(Satya.NotStanding.selector);
        satya.withdraw(id);
    }

    /// @dev A friend's weak objection must not get in ahead of a review by lot.
    function test_aFriendCannotShieldAPickedStatement() public {
        uint64 id = _declare(ALICE, 10);
        skip(1 days);
        vm.prank(_wallet(BOB));
        vm.expectRevert(Satya.DrawLotFirst.selector);
        satya.challenge(id, PROOF);
    }

    function test_noReviewsBeforeThereAreEnoughJurors() public {
        identity.setSeats(99);
        Satya young = new Satya(identity, beacon);
        vm.prank(_wallet(ALICE));
        young.openAccount();
        vm.prank(_wallet(ALICE));
        uint64 id = young.declare("c", 20, _none());
        bytes32 seed = keccak256("lot");
        while (!young.isPicked(seed, id, 20)) seed = keccak256(abi.encode(seed));
        beacon.force(beacon.roundAt(block.timestamp + 1 days + satya.BEACON_DELAY()), seed);
        skip(1 days + 2 minutes);
        assertFalse(young.drawLot(id));

        vm.prank(_wallet(BOB));
        young.openAccount();
        vm.prank(_wallet(BOB));
        vm.expectRevert(Satya.JuryNotReady.selector);
        young.challenge(id, PROOF);
    }

    function test_silenceAfterALotCountsAsConceded() public {
        uint64 id = _declare(ALICE, 30);
        _passFirstDay(id, true);
        uint64 caseId = satya.statement(id).openCase;
        vm.expectRevert(Satya.TooEarly.selector);
        satya.closeUnanswered(caseId);
        skip(14 days);
        vm.expectRevert(Satya.Unanswered.selector);
        satya.summonJury(caseId);
        satya.closeUnanswered(caseId);

        _expectStatus(id, Satya.Status.Conceded);
        assertEq(satya.wordOf(ALICE), 35 * ONE, "half of the stake");
        assertEq(satya.freeOf(ALICE), 35 * ONE);
        assertEq(satya.account(ALICE).conceded, 1);
    }

    function test_fiveCanClearAStatement() public {
        uint64 id = _declare(ALICE, 30);
        _passFirstDay(id, true);
        uint64 caseId = satya.statement(id).openCase;
        _respond(caseId);
        _juryVotes(caseId, 2, 3, 0);
        assertEq(jury.panelInfo(_panel(caseId)).jurors.length, 5);
        _expectStatus(id, Satya.Status.Standing);
        assertTrue(satya.statement(id).reviewed);
        assertEq(satya.account(ALICE).reviewed, 1);
        assertEq(satya.wordOf(ALICE), 50 * ONE);
    }

    function test_twoOfFiveAreNotEnoughToClear() public {
        uint64 id = _declare(ALICE, 30);
        _passFirstDay(id, true);
        uint64 caseId = satya.statement(id).openCase;
        _respond(caseId);
        _juryVotes(caseId, 0, 2, 3);
        assertFalse(satya.statement(id).reviewed);
        assertTrue(satya.caseOf(caseId).fullJury);
    }

    function test_fiveCannotRefuteOnlyFifteenCan() public {
        uint64 id = _declare(ALICE, 30);
        _passFirstDay(id, true);
        uint64 caseId = satya.statement(id).openCase;
        _respond(caseId);
        uint64 first = _panel(caseId);
        _juryVotes(caseId, 5, 0, 0);
        _expectStatus(id, Satya.Status.UnderReview);
        assertEq(satya.wordOf(ALICE), 50 * ONE, "nothing lost yet");
        assertTrue(_panel(caseId) != first);

        _juryVotes(caseId, 10, 5, 0);
        assertEq(jury.panelInfo(_panel(caseId)).jurors.length, 15);
        _expectStatus(id, Satya.Status.Refuted);
        assertEq(satya.wordOf(ALICE), 20 * ONE);
    }

    function test_fifteenCanStillClearAfterDoubts() public {
        uint64 id = _declare(ALICE, 30);
        _passFirstDay(id, true);
        uint64 caseId = satya.statement(id).openCase;
        _respond(caseId);
        _juryVotes(caseId, 3, 2, 0);
        _juryVotes(caseId, 0, 10, 5);
        assertTrue(satya.statement(id).reviewed);
        assertEq(satya.wordOf(ALICE), 50 * ONE);
    }

    function test_authorMayStillConcedeAfterTheFirstLook() public {
        uint64 id = _declare(ALICE, 30);
        _passFirstDay(id, true);
        uint64 caseId = satya.statement(id).openCase;
        _respond(caseId);
        _juryVotes(caseId, 5, 0, 0);
        vm.prank(_wallet(ALICE));
        satya.concede(caseId);
        assertEq(satya.wordOf(ALICE), 35 * ONE);
    }
}

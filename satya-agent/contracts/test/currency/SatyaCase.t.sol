// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Satya} from "../../src/currency/Satya.sol";
import {SatyaJury} from "../../src/currency/SatyaJury.sol";
import {SatyaTestBase} from "./SatyaTestBase.sol";

/// @dev Objections, what they cost, and what a refuted statement means for its author.
contract SatyaCaseTest is SatyaTestBase {
    // ------------------------------------------------------------ outcomes

    function test_refutedStatementCostsExactlyTheStake() public {
        uint64 id = _declareQuiet(ALICE, 30);
        uint64 caseId = _challenge(BOB, id);
        assertEq(satya.freeOf(BOB), 40 * ONE);
        _respond(caseId);
        _juryVotes(caseId, 10, 5, 0);

        _expectStatus(id, Satya.Status.Refuted);
        assertEq(satya.wordOf(ALICE), 20 * ONE);
        assertEq(satya.freeOf(ALICE), 20 * ONE, "stake is no longer bound");
        assertEq(satya.wordOf(BOB), 50 * ONE, "the objector gets the stake back and not more");
        assertEq(satya.freeOf(BOB), 50 * ONE);
        assertEq(satya.account(ALICE).refuted, 1);
        vm.expectRevert(Satya.CaseIsClosed.selector);
        satya.settle(caseId);
    }

    /// @dev Compared with a neighbour who did nothing: uncovering a lie pays nothing. If it
    ///      did, people would plant lies to uncover them.
    function test_uncoveringALiePaysNothing() public {
        _serve(BOB);
        _serve(CAROL);
        uint64 id = _declareQuiet(ALICE, 30);
        uint64 caseId = _challenge(BOB, id);
        _respond(caseId);
        _juryVotes(caseId, 15, 0, 0);
        _expectStatus(id, Satya.Status.Refuted);
        assertGt(satya.wordOf(BOB), 50 * ONE, "both are growing, far from any limit");
        assertLt(satya.wordOf(BOB), 60 * ONE);
        assertApproxEqAbs(satya.wordOf(BOB), satya.wordOf(CAROL), 10);
    }

    function test_unfoundedObjectionCostsTheObjector() public {
        uint64 id = _declareQuiet(ALICE, 30);
        uint64 caseId = _challenge(BOB, id);
        _respond(caseId);
        _juryVotes(caseId, 0, 10, 5);
        _expectStatus(id, Satya.Status.Standing);
        assertFalse(satya.statement(id).reviewed, "only a lot earns that mark, not a friend's objection");
        assertEq(satya.wordOf(ALICE), 50 * ONE);
        assertEq(satya.wordOf(BOB), 40 * ONE);
        assertEq(satya.freeOf(BOB), 40 * ONE);
    }

    /// @dev Fifteen people looked and could not tell. The author keeps everything; whoever
    ///      called them pays half.
    function test_unsettledObjectionCostsHalfAndLeavesTheAuthorAlone() public {
        uint64 id = _declareQuiet(ALICE, 30);
        uint64 caseId = _challenge(BOB, id);
        _respond(caseId);
        _juryVotes(caseId, 9, 6, 0);
        _expectOutcome(caseId, Satya.Outcome.Undecided);
        _expectStatus(id, Satya.Status.Standing);
        assertEq(satya.wordOf(ALICE), 50 * ONE);
        assertEq(satya.account(ALICE).lastStrikeAt, 0);
        assertEq(satya.wordOf(BOB), 45 * ONE);
        assertEq(satya.freeOf(BOB), 45 * ONE);
    }

    /// @dev Ten votes are needed out of fifteen drawn, not out of those who showed up.
    function test_missingJurorsNeverHelpToConvict() public {
        uint64 id = _declareQuiet(ALICE, 30);
        uint64 caseId = _challenge(BOB, id);
        _respond(caseId);
        _juryVotes(caseId, 9, 0, 1);
        _expectOutcome(caseId, Satya.Outcome.Undecided);
        assertEq(satya.wordOf(ALICE), 50 * ONE);
    }

    /// @dev Too few came for any verdict. That is nobody's fault, so nobody pays.
    function test_noJuryMeansNoLoss() public {
        uint64 id = _declareQuiet(ALICE, 30);
        uint64 caseId = _challenge(BOB, id);
        _respond(caseId);
        _juryVotes(caseId, 9, 0, 0);
        _expectOutcome(caseId, Satya.Outcome.NoJury);
        _expectStatus(id, Satya.Status.Standing);
        assertEq(satya.wordOf(ALICE), 50 * ONE);
        assertEq(satya.freeOf(BOB), 50 * ONE);
    }

    /// @dev Author and objector may be one human under two names, and nobody can see it. So
    ///      an objection that leaves the statement standing must never be free.
    function test_objectingToOneselfIsAlwaysALoss() public {
        uint256[3] memory refuted = [uint256(0), 9, 0];
        uint256[3] memory upheld = [uint256(10), 6, 0];
        for (uint256 i; i < 3; ++i) {
            uint64 id = _declareQuiet(ALICE, 10);
            int256 before = satya.wordOf(ALICE) + satya.wordOf(BOB);
            uint64 caseId = _challenge(BOB, id);
            if (i == 2) {
                vm.prank(_wallet(BOB));
                satya.dropObjection(caseId);
            } else {
                _respond(caseId);
                _juryVotes(caseId, refuted[i], upheld[i], 0);
            }
            _expectStatus(id, Satya.Status.Standing);
            assertLt(satya.wordOf(ALICE) + satya.wordOf(BOB), before);
            _refill(BOB);
        }
    }

    function test_silenceAfterAnObjectionDoesNotConvict() public {
        uint64 id = _declareQuiet(ALICE, 30);
        uint64 caseId = _challenge(BOB, id);
        vm.expectRevert(Satya.NoJuryYet.selector);
        satya.settle(caseId);
        vm.expectRevert(Satya.TooEarly.selector);
        satya.summonJury(caseId);
        skip(14 days);
        vm.expectRevert(Satya.AlreadyResponded.selector);
        satya.closeUnanswered(caseId);
        satya.summonJury(caseId);
        vm.expectRevert(Satya.JuryAlreadySummoned.selector);
        satya.summonJury(caseId);
        _juryVotes(caseId, 9, 0, 6);
        assertEq(satya.wordOf(ALICE), 50 * ONE);
    }

    function test_concedingHalvesTheLoss() public {
        uint64 id = _declareQuiet(ALICE, 30);
        uint64 caseId = _challenge(BOB, id);
        vm.prank(_wallet(BOB));
        vm.expectRevert(Satya.NotYourStatement.selector);
        satya.concede(caseId);
        vm.prank(_wallet(ALICE));
        satya.concede(caseId);
        assertEq(satya.wordOf(ALICE), 35 * ONE);
        assertEq(satya.wordOf(BOB), 50 * ONE);
        _expectStatus(id, Satya.Status.Conceded);
        assertEq(satya.account(ALICE).halfWordUntil, block.timestamp + 183 days);
    }

    function test_steppingBackFromAnObjectionCostsHalf() public {
        uint64 id = _declareQuiet(ALICE, 30);
        uint64 caseId = _challenge(BOB, id);
        vm.prank(_wallet(ALICE));
        vm.expectRevert(Satya.NotYourObjection.selector);
        satya.dropObjection(caseId);
        vm.prank(_wallet(BOB));
        satya.dropObjection(caseId);
        assertEq(satya.wordOf(BOB), 45 * ONE);
        assertEq(satya.freeOf(BOB), 45 * ONE);
        _expectStatus(id, Satya.Status.Standing);
    }

    /// @dev Nobody can wait for the jurors' names and then decide whether to give in.
    function test_givingInIsOverOnceTheJurySits() public {
        uint64 id = _declareQuiet(ALICE, 30);
        uint64 caseId = _challenge(BOB, id);
        _respond(caseId);
        skip(2 minutes);
        jury.draw(_panel(caseId), 1000);
        vm.prank(_wallet(ALICE));
        vm.expectRevert(Satya.JuryAlreadySeated.selector);
        satya.concede(caseId);
        vm.prank(_wallet(BOB));
        vm.expectRevert(Satya.JuryAlreadySeated.selector);
        satya.dropObjection(caseId);
    }

    function test_concedingSendsTheSummonedJuryHome() public {
        uint64 id = _declareQuiet(ALICE, 30);
        uint64 caseId = _challenge(BOB, id);
        _respond(caseId);
        uint64 panelId = _panel(caseId);
        vm.prank(_wallet(ALICE));
        satya.concede(caseId);
        skip(2 minutes);
        vm.expectRevert(SatyaJury.PanelClosed.selector);
        jury.draw(panelId, 1000);
    }

    function test_backersShareTheFate() public {
        uint64 id = _declareWith(ALICE, 10, _invite(BOB));
        vm.prank(_wallet(BOB));
        satya.back(id, 25);
        _passFirstDay(id, false);
        vm.prank(_wallet(BOB));
        vm.expectRevert(Satya.InvolvedYourself.selector);
        satya.challenge(id, PROOF);
        uint64 caseId = _challenge(CAROL, id);
        _respond(caseId);
        _juryVotes(caseId, 15, 0, 0);
        assertEq(satya.wordOf(ALICE), 40 * ONE);
        assertEq(satya.wordOf(BOB), 25 * ONE);
        assertEq(satya.account(BOB).refuted, 0, "a loss, but no strike");
        assertEq(satya.account(BOB).lastStrikeAt, 0);
    }

    // ------------------------------------------------------------- strikes

    function test_secondRefutationWithinThreeYearsTakesEverything() public {
        _getRefuted(ALICE, 5, BOB);
        _refill(ALICE);
        _getRefuted(ALICE, 5, BOB);
        assertEq(satya.wordOf(ALICE), 0);
    }

    function test_thirdRefutationMeansAboutAYearOfSilence() public {
        _getRefuted(ALICE, 5, BOB);
        _refill(ALICE);
        _getRefuted(ALICE, 5, BOB);
        _refill(ALICE);
        _getRefuted(ALICE, 5, BOB);
        assertEq(satya.wordOf(ALICE), -100 * ONE);
        assertEq(satya.balanceOf(_wallet(ALICE)), 0);

        skip(49 weeks);
        assertLt(satya.wordOf(ALICE), 0);
        bytes32 commitment = satya.commitmentOf(_opening(1));
        vm.prank(_wallet(ALICE));
        vm.expectRevert(Satya.NotEnoughFree.selector);
        satya.declare(commitment, 1, _none());
        skip(26 weeks);
        assertEq(satya.wordOf(ALICE), 50 * ONE, "nobody is silenced forever");
    }

    function test_strikesAreForgottenAfterThreeYears() public {
        _getRefuted(ALICE, 5, BOB);
        skip(3 * 365 days);
        _getRefuted(ALICE, 5, BOB);
        assertEq(satya.wordOf(ALICE), 45 * ONE);
    }

    function test_aStrikeMeansHalfAWordForAYearEvenForJurors() public {
        _serve(ALICE);
        skip(25 weeks);
        assertEq(satya.wordOf(ALICE), 100 * ONE);
        _serve(ALICE);
        _getRefuted(ALICE, 10, BOB);
        assertEq(satya.wordOf(ALICE), 90 * ONE);
        assertEq(satya.account(ALICE).servesUntil, 0);

        identity.proveService(_name(ALICE), type(uint64).max);
        uint256 until = block.timestamp + 365 days;
        vm.prank(_wallet(ALICE));
        vm.expectRevert(abi.encodeWithSelector(Satya.HalfWordOnly.selector, until));
        satya.noteService();
        skip(20 weeks);
        assertEq(satya.wordOf(ALICE), 50 * ONE);
        vm.warp(until);
        vm.prank(_wallet(ALICE));
        satya.noteService();
        skip(25 weeks);
        assertEq(satya.wordOf(ALICE), 100 * ONE);
    }

    // ----------------------------------------------------- after-liability

    /// @dev A transferable coin could be moved away by then. A word cannot.
    function test_liabilityOutlivesTheThirtyDays() public {
        uint64 id = _declareQuiet(ALICE, 50);
        skip(30 days);
        satya.release(id);
        _declareQuiet(ALICE, 50); // the word is bound elsewhere by now
        assertEq(satya.freeOf(ALICE), 0);

        uint64 caseId = _challenge(BOB, id);
        _respond(caseId);
        _juryVotes(caseId, 10, 0, 5);
        assertEq(satya.wordOf(ALICE), 0);
        assertEq(satya.freeOf(ALICE), -50 * ONE, "a debt that time pays back first");
        skip(25 weeks);
        assertEq(satya.wordOf(ALICE), 50 * ONE);
    }

    function test_liabilityEndsAfterThreeYears() public {
        uint64 id = _declareQuiet(ALICE, 50);
        vm.warp(satya.statement(id).at + 3 * 365 days);
        vm.prank(_wallet(BOB));
        vm.expectRevert(Satya.TooLate.selector);
        satya.challenge(id, PROOF);
    }

    function test_noLossGoesBelowTheDeepestDebt() public {
        uint64 backed = _declareWith(BOB, 10, _invite(ALICE));
        vm.prank(_wallet(ALICE));
        satya.back(backed, 20);
        _passFirstDay(backed, false);
        uint64[3] memory ids;
        for (uint256 i; i < 3; ++i) {
            ids[i] = _declareQuiet(ALICE, 5);
        }
        for (uint256 i; i < 3; ++i) {
            uint64 lie = _challenge(CAROL, ids[i]);
            _respond(lie);
            _juryVotes(lie, 12, 0, 3);
        }
        assertEq(satya.wordOf(ALICE), -100 * ONE);

        uint64 caseId = _challenge(DAVE, backed);
        vm.prank(_wallet(BOB));
        satya.concede(caseId);
        assertEq(satya.wordOf(ALICE), -100 * ONE);
    }

    /// @dev Conceding halves the way to the deepest debt, not a loss beyond it.
    function test_concedingInDebtHalvesTheRestOfTheWayDown() public {
        uint64 own = _declareQuiet(ALICE, 50);
        skip(30 days);
        satya.release(own);
        uint64[3] memory backed;
        for (uint256 i; i < 3; ++i) {
            backed[i] = _declareWith(BOB, 5, _invite(ALICE));
            vm.prank(_wallet(ALICE));
            satya.back(backed[i], 50);
            _passFirstDay(backed[i], false);
            skip(30 days);
            satya.release(backed[i]);
        }
        for (uint256 i; i < 3; ++i) {
            uint64 lie = _challenge(CAROL, backed[i]);
            _respond(lie);
            _juryVotes(lie, 10, 0, 0);
        }
        int256 word = satya.wordOf(ALICE);
        assertLt(word, -90 * ONE);
        assertEq(satya.account(ALICE).lastStrikeAt, 0);

        uint64 caseId = _challenge(DAVE, own);
        vm.prank(_wallet(ALICE));
        satya.concede(caseId);
        assertEq(satya.wordOf(ALICE), word - (word + 100 * ONE) / 2);
    }

    function test_stakesStayBoundWhileACaseIsOpen() public {
        uint64 id = _declareQuiet(ALICE, 30);
        skip(28 days);
        uint64 caseId = _challenge(BOB, id);
        skip(5 days);
        vm.expectRevert(Satya.StillBound.selector);
        satya.release(id);
        vm.prank(_wallet(BOB));
        satya.dropObjection(caseId);
        satya.release(id);
        assertEq(satya.freeOf(ALICE), 50 * ONE);
    }

    // ---------------------------------------------------------- objections

    function test_everyFurtherObjectionCostsMore() public {
        assertEq(satya.objectionStake(0), 10);
        assertEq(satya.objectionStake(1), 20);
        assertEq(satya.objectionStake(2), 40);
        assertEq(satya.objectionStake(3), 40, "half a word is always enough to object");
        assertEq(satya.objectionStake(200), 40);

        uint64 id = _declareQuiet(ALICE, 30);
        uint64 caseId = _challenge(BOB, id);
        vm.prank(_wallet(CAROL));
        vm.expectRevert(Satya.NotStanding.selector);
        satya.challenge(id, PROOF);
        _respond(caseId);
        _juryVotes(caseId, 0, 10, 5);

        _challenge(CAROL, id);
        assertEq(satya.freeOf(CAROL), 30 * ONE);
    }

    function test_objectionNeedsEvidenceAndAnOutsider() public {
        uint64 id = _declare(ALICE, 30);
        vm.prank(_wallet(BOB));
        vm.expectRevert(Satya.TooEarly.selector);
        satya.challenge(id, PROOF);
        _passFirstDay(id, false);
        vm.prank(_wallet(BOB));
        vm.expectRevert(Satya.EmptyCommitment.selector);
        satya.challenge(id, 0);
        vm.prank(_wallet(ALICE));
        vm.expectRevert(Satya.InvolvedYourself.selector);
        satya.challenge(id, PROOF);
    }

    function test_respondRules() public {
        uint64 id = _declareQuiet(ALICE, 30);
        uint64 caseId = _challenge(BOB, id);
        vm.prank(_wallet(BOB));
        vm.expectRevert(Satya.NotYourStatement.selector);
        satya.respond(caseId, PROOF);
        vm.startPrank(_wallet(ALICE));
        vm.expectRevert(Satya.EmptyCommitment.selector);
        satya.respond(caseId, 0);
        satya.respond(caseId, PROOF);
        vm.expectRevert(Satya.AlreadyResponded.selector);
        satya.respond(caseId, PROOF);
        vm.stopPrank();
    }

    function test_respondingTooLate() public {
        uint64 id = _declareQuiet(ALICE, 30);
        uint64 caseId = _challenge(BOB, id);
        skip(14 days);
        vm.prank(_wallet(ALICE));
        vm.expectRevert(Satya.TooLate.selector);
        satya.respond(caseId, PROOF);
    }

    /// @dev Defending oneself must not depend on renewing the passport proof in time.
    function test_defenceWorksWithAnExpiredProof() public {
        uint64 id = _declareQuiet(ALICE, 30);
        uint64 caseId = _challenge(BOB, id);
        identity.proveName(_wallet(ALICE), _name(ALICE), uint64(block.timestamp - 1));
        vm.prank(_wallet(ALICE));
        satya.respond(caseId, PROOF);
        vm.prank(_wallet(ALICE));
        satya.concede(caseId);
    }

    function test_deadBeaconCannotTrapAnyStake() public {
        uint64 id = _declareQuiet(ALICE, 30);
        uint64 caseId = _challenge(BOB, id);
        _respond(caseId);
        beacon.setSilent(true);
        skip(30 days - 1);
        vm.expectRevert(SatyaJury.TooEarly.selector);
        satya.settle(caseId);
        skip(1);
        satya.settle(caseId);
        _expectOutcome(caseId, Satya.Outcome.NoJury);
        satya.release(id);
        assertEq(satya.freeOf(ALICE), 50 * ONE);
        assertEq(satya.freeOf(BOB), 50 * ONE);
    }

    function test_unknownCase() public {
        vm.expectRevert(Satya.UnknownCase.selector);
        satya.settle(1);
    }

    // ------------------------------------------------- proof without a jury

    function test_contradictingOneselfNeedsNoJury() public {
        Satya.Opening memory human = _opening(1);
        Satya.Opening memory machine = _opening(3);
        bytes32 c1 = satya.commitmentOf(human);
        bytes32 c3 = satya.commitmentOf(machine);
        vm.startPrank(_wallet(ALICE));
        uint64 a = satya.declare(c1, 20, _none());
        uint64 b = satya.declare(c3, 5, _none());
        vm.stopPrank();
        vm.expectRevert(Satya.TooEarly.selector);
        satya.proveContradiction(a, human, b, machine);
        skip(1 days);

        vm.prank(address(0xCAFE)); // no account needed: it is a proof, not an opinion
        satya.proveContradiction(a, human, b, machine);
        _expectStatus(a, Satya.Status.Refuted);
        _expectStatus(b, Satya.Status.Refuted);
        assertEq(satya.wordOf(ALICE), 25 * ONE);
        assertEq(satya.freeOf(ALICE), 25 * ONE);
        assertEq(satya.account(ALICE).refuted, 2);
        assertEq(satya.account(ALICE).strikeBeforeAt, 0, "one lie, one strike");
    }

    function test_correctedStatementIsNoContradiction() public {
        Satya.Opening memory human = _opening(1);
        Satya.Opening memory mixed = _opening(2);
        bytes32 c1 = satya.commitmentOf(human);
        bytes32 c2 = satya.commitmentOf(mixed);
        vm.startPrank(_wallet(ALICE));
        uint64 a = satya.declare(c1, 20, _none());
        satya.withdraw(a);
        uint64 b = satya.declare(c2, 5, _none());
        vm.stopPrank();
        skip(1 days);
        vm.expectRevert(Satya.NotStanding.selector);
        satya.proveContradiction(a, human, b, mixed);
    }

    function test_whatIsNotAContradiction() public {
        Satya.Opening memory human = _opening(1);
        Satya.Opening memory machine = _opening(3);
        Satya.Opening memory other = Satya.Opening({contentHash: "another text", kind: 3, salt: "s"});
        Satya.Opening memory foreignKind = Satya.Opening({contentHash: TEXT, kind: 9, salt: "s"});
        bytes32[4] memory c = [
            satya.commitmentOf(human),
            satya.commitmentOf(machine),
            satya.commitmentOf(other),
            satya.commitmentOf(foreignKind)
        ];
        vm.startPrank(_wallet(ALICE));
        uint64 a = satya.declare(c[0], 1, _none());
        uint64 same = satya.declare(c[0], 1, _none());
        uint64 different = satya.declare(c[2], 1, _none());
        uint64 kind9 = satya.declare(c[3], 1, _none());
        vm.stopPrank();
        vm.prank(_wallet(BOB));
        uint64 byBob = satya.declare(c[1], 1, _none());
        skip(1 days);

        bytes4 no = Satya.NotContradictory.selector;
        vm.expectRevert(no);
        satya.proveContradiction(a, human, a, human);
        vm.expectRevert(no);
        satya.proveContradiction(a, human, same, human);
        vm.expectRevert(no);
        satya.proveContradiction(a, human, different, other);
        vm.expectRevert(no);
        satya.proveContradiction(a, human, kind9, foreignKind);
        vm.expectRevert(no); // two people disagreeing is not a lie
        satya.proveContradiction(a, human, byBob, machine);
        vm.expectRevert(no); // wrong opening
        satya.proveContradiction(a, machine, same, human);
    }

    // ------------------------------------------------------------- helpers

    /// @dev Let time pass until the account is back at 50 and nothing is bound.
    function _refill(uint32 id) private {
        skip(30 weeks);
        assertEq(satya.freeOf(id), 50 * ONE);
    }
}

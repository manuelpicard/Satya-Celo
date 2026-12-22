// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {Satya} from "../../src/currency/Satya.sol";
import {SatyaJury} from "../../src/currency/SatyaJury.sol";
import {MockIdentity, MockBeacon} from "../mocks/CurrencyMocks.sol";
import {SatyaTestBase} from "./SatyaTestBase.sol";

/// @dev Plays the whole town at random: speaking, backing, objecting, judging, staying
///      away, changing wallets, coming back under a new name, letting time pass. No action
///      may ever revert (every call is checked to be allowed first) and no action may make
///      anyone richer.
contract Town is Test {
    Satya internal immutable satya;
    SatyaJury internal immutable jury;
    MockIdentity internal immutable identity;
    MockBeacon internal immutable beacon;

    bool public someoneGained;
    uint256[7] public outcomes;
    uint256 public contradictions;

    mapping(uint64 statement => Satya.Opening) private _openings;
    mapping(uint64 panelId => mapping(bytes32 seat => SatyaJury.Vote)) private _votes;
    uint160 private _wallets = 0xF0000000;

    constructor(Satya satya_, MockIdentity identity_, MockBeacon beacon_) {
        satya = satya_;
        jury = satya_.jury();
        identity = identity_;
        beacon = beacon_;
    }

    /// @dev Whatever happens inside happens at one moment in time, so no word may rise.
    modifier nobodyGains() {
        uint32 count = satya.accountCount();
        int256[] memory before = new int256[](count + 1);
        for (uint32 i = 1; i <= count; ++i) {
            before[i] = satya.wordOf(i);
        }
        _;
        for (uint32 i = 1; i <= count; ++i) {
            if (satya.wordOf(i) > before[i]) someoneGained = true;
        }
    }

    function wait_(uint256 seed) external {
        skip(bound(seed, 1 hours, 3 days));
    }

    function newcomer(uint256 seed) external nobodyGains {
        if (satya.accountCount() > 40) return;
        address wallet = address(++_wallets);
        bytes32 name = keccak256(abi.encode("newcomer", wallet));
        identity.proveName(wallet, name, type(uint64).max);
        if (seed % 4 == 0) identity.setRestart(name);
        vm.prank(wallet);
        uint32 id = satya.openAccount();
        assertEq(satya.wordOf(id), seed % 4 == 0 ? satya.DEEPEST_DEBT() : satya.START());
    }

    function changeWallet(uint256 who) external nobodyGains {
        identity.proveName(address(++_wallets), satya.account(_someone(who)).name, type(uint64).max);
    }

    function showService(uint256 who) external nobodyGains {
        uint32 id = _someone(who);
        if (satya.account(id).halfWordUntil > block.timestamp) return;
        identity.proveService(satya.account(id).name, uint64(block.timestamp + 122 days));
        vm.prank(_walletOf(id));
        satya.noteService();
    }

    function speak(uint256 who, uint256 stakeSeed, uint256 kindSeed, uint256 guest) external nobodyGains {
        uint32 author = _someone(who);
        uint8 stake = _affordable(author, stakeSeed);
        if (stake == 0) return;
        Satya.Opening memory o = Satya.Opening({
            contentHash: keccak256(abi.encode(kindSeed % 40)),
            kind: uint8((kindSeed >> 16) % 4 + 1),
            salt: bytes32(stakeSeed)
        });
        bytes32 commitment = satya.commitmentOf(o);
        uint32[] memory invited = new uint32[](1);
        invited[0] = _someone(guest);
        vm.prank(_walletOf(author));
        uint64 id = satya.declare(commitment, stake, invited);
        _openings[id] = o;

        uint8 more = _affordable(invited[0], kindSeed);
        if (invited[0] != author && more != 0) {
            vm.prank(_walletOf(invited[0]));
            satya.back(id, more);
        }
    }

    function stepBack(uint256 pick, bool asBacker) external nobodyGains {
        (uint64 id, Satya.Statement memory s) = _statement(pick);
        if (id == 0 || s.status != Satya.Status.Standing) return;
        bool fallen = block.timestamp >= s.at + 1 days && block.timestamp < s.at + 30 days;
        if (fallen && !s.lotDrawn) return;
        if (!asBacker) {
            vm.prank(_walletOf(s.author));
            satya.withdraw(id);
        } else if (s.backed != 0) {
            vm.prank(_walletOf(satya.backings(id)[0].account));
            satya.takeBack(id);
        }
    }

    function readLot(uint256 pick) external nobodyGains {
        (uint64 id, Satya.Statement memory s) = _statement(pick);
        if (id == 0 || s.status != Satya.Status.Standing || s.lotDrawn || !_lotIsOut(s)) return;
        satya.drawLot(id);
    }

    function release(uint256 pick) external nobodyGains {
        (uint64 id, Satya.Statement memory s) = _statement(pick);
        if (id == 0 || s.released || s.status == Satya.Status.UnderReview) return;
        if (block.timestamp < s.at + 30 days) return;
        satya.release(id);
    }

    function object(uint256 who, uint256 pick) external nobodyGains {
        (uint64 id, Satya.Statement memory s) = _statement(pick);
        if (id == 0 || s.status != Satya.Status.Standing) return;
        if (block.timestamp < s.at + 1 days || block.timestamp >= s.at + 3 * 365 days) return;
        if (block.timestamp < s.at + 30 days && !s.lotDrawn) {
            if (!_lotIsOut(s) || satya.drawLot(id)) return;
        }
        uint32 me = _someone(who);
        if (me == s.author || satya.backings(id)[0].account == me) return;
        if (satya.freeOf(me) < int256(uint256(satya.objectionStake(s.objections))) * 1e18) return;
        vm.prank(_walletOf(me));
        satya.challenge(id, "evidence");
    }

    function contradict(uint256 pick) external nobodyGains {
        (uint64 a, Satya.Statement memory sa) = _statement(pick);
        if (a == 0) return;
        // look for a partner nearby, otherwise this would hardly ever hit
        for (uint64 b = 1; b <= satya.statementCount(); ++b) {
            Satya.Statement memory sb = satya.statement(b);
            if (b == a || sa.author != sb.author) continue;
            if (sa.status != Satya.Status.Standing || sb.status != Satya.Status.Standing) continue;
            if (block.timestamp < sa.at + 1 days || block.timestamp < sb.at + 1 days) continue;
            if (block.timestamp >= sa.at + 1095 days || block.timestamp >= sb.at + 1095 days) continue;
            Satya.Opening memory oa = _openings[a];
            Satya.Opening memory ob = _openings[b];
            if (oa.contentHash != ob.contentHash || oa.kind == ob.kind || oa.kind > 3 || ob.kind > 3) continue;
            satya.proveContradiction(a, oa, b, ob);
            ++contradictions;
            return;
        }
    }

    /// @dev Take the next step in a case, whatever it is.
    function advance(uint256 pick, uint256 seed) external nobodyGains {
        uint64 count = satya.caseCount();
        if (count == 0) return;
        uint64 caseId = uint64(bound(pick, 1, count));
        for (uint64 i; i < count && satya.caseOf(caseId).outcome != Satya.Outcome.Open; ++i) {
            caseId = caseId % count + 1;
        }
        Satya.Case memory c = satya.caseOf(caseId);
        if (c.outcome != Satya.Outcome.Open) return;

        SatyaJury.Panel memory p = jury.panelInfo(c.panel);
        if (!jury.isSeated(c.panel)) _beforeTheJury(caseId, c, p, seed);
        else if (p.verdict != SatyaJury.Verdict.Pending || block.timestamp >= p.voteFrom + 7 days) satya.settle(caseId);
        else if (block.timestamp < p.voteFrom + 4 days) _sealVotes(c.panel, p, seed);
        else _openVotes(c.panel, p);
        outcomes[uint8(satya.caseOf(caseId).outcome)]++;
    }

    // ------------------------------------------------------------- helpers

    function _beforeTheJury(uint64 caseId, Satya.Case memory c, SatyaJury.Panel memory p, uint256 seed) private {
        address author = _walletOf(satya.statement(c.statement).author);
        if (seed % 11 == 0) {
            vm.prank(author);
            satya.concede(caseId);
        } else if (seed % 11 == 1 && c.challenger != 0) {
            vm.prank(_walletOf(c.challenger));
            satya.dropObjection(caseId);
        } else if (c.panel != 0) {
            if (block.timestamp >= p.summonedAt + 30 days) satya.settle(caseId);
            else if (block.timestamp >= p.summonedAt + 2 minutes) jury.draw(c.panel, seed % 50 + 1);
        } else if (block.timestamp < c.openedAt + 14 days) {
            if (seed % 3 == 0) return;
            vm.prank(author);
            satya.respond(caseId, "answer");
        } else if (c.challenger == 0) {
            satya.closeUnanswered(caseId);
        } else {
            satya.summonJury(caseId);
        }
    }

    function _sealVotes(uint64 panelId, SatyaJury.Panel memory p, uint256 seed) private {
        // Every jury leans one way, so that all outcomes occur. In some, most stay away.
        uint256 mood = uint256(keccak256(abi.encode(panelId))) % 4;
        for (uint256 i; i < p.jurors.length; ++i) {
            bytes32 seat = p.jurors[i];
            uint256 dice = uint256(keccak256(abi.encode(seed, seat)));
            if (_votes[panelId][seat] != SatyaJury.Vote.None || dice % (mood == 0 ? 2 : 20) == 0) continue;
            SatyaJury.Vote vote = dice % 7 == 0 || mood == 0 ? SatyaJury.Vote.Undecided : SatyaJury.Vote(mood);
            _votes[panelId][seat] = vote;
            bytes32 sealedVote = jury.sealVote(panelId, seat, vote, bytes32(i));
            vm.prank(jury.keyOf(panelId, seat));
            jury.commitVote(panelId, seat, sealedVote);
        }
    }

    function _openVotes(uint64 panelId, SatyaJury.Panel memory p) private {
        for (uint256 i; i < p.jurors.length; ++i) {
            SatyaJury.Vote vote = _votes[panelId][p.jurors[i]];
            if (vote == SatyaJury.Vote.None || jury.dutyOf(panelId, p.jurors[i]) != SatyaJury.Duty.Called) continue;
            jury.revealVote(panelId, p.jurors[i], vote, bytes32(i));
        }
    }

    function _lotIsOut(Satya.Statement memory s) private view returns (bool) {
        return block.timestamp >= s.at + 1 days + 2 minutes && block.timestamp < s.at + 30 days;
    }

    function _walletOf(uint32 id) private view returns (address) {
        return identity.walletOf(satya.account(id).name);
    }

    /// @dev Few people talk a lot: that is how strikes add up.
    function _someone(uint256 seed) private view returns (uint32) {
        if (seed % 2 == 0) return uint32(bound(seed / 2, 11, 18));
        return uint32(bound(seed / 2, 1, satya.accountCount()));
    }

    function _affordable(uint32 id, uint256 seed) private view returns (uint8) {
        int256 free = satya.freeOf(id) / 1e18;
        if (free <= 0) return 0;
        return uint8(bound(seed, 1, uint256(free)));
    }

    function _statement(uint256 pick) private view returns (uint64 id, Satya.Statement memory s) {
        uint64 count = satya.statementCount();
        if (count == 0) return (0, s);
        // prefer recent statements
        id = count - uint64(bound(pick, 0, count < 12 ? count - 1 : 11));
        s = satya.statement(id);
    }
}

/// forge-config: default.invariant.runs = 16
/// forge-config: default.invariant.depth = 200
/// forge-config: default.invariant.fail-on-revert = true
contract SatyaInvariantTest is SatyaTestBase {
    Town internal town;

    function setUp() public override {
        super.setUp();
        town = new Town(satya, identity, beacon);
        targetContract(address(town));
    }

    function invariant_theRulesHoldWhateverPeopleDo() public view {
        assertFalse(town.someoneGained(), "only time creates Satya, no move in the game does");
        _checkAccounts();
        _checkStatements();
        _checkPanels();
    }

    /// @dev The same town for a longer time with fixed dice, to be sure that the random
    ///      games really get to every kind of outcome.
    function test_aLongRandomGameReachesEveryOutcome() public {
        vm.pauseGasMetering();
        for (uint256 i; i < 5000; ++i) {
            uint256 a = uint256(keccak256(abi.encode("a", i)));
            uint256 b = uint256(keccak256(abi.encode("b", i)));
            uint256 move = uint256(keccak256(abi.encode("move", i))) % 12;
            if (move == 0) town.wait_(a);
            else if (move == 1) town.speak(a, b, a >> 8, b >> 8);
            else if (move == 2) town.speak(a, b, a >> 8, b >> 8);
            else if (move == 3) town.readLot(a);
            else if (move == 4) town.object(a, b);
            else if (move == 5) town.release(a);
            else if (move == 6) town.contradict(a);
            else if (move == 7) town.showService(a);
            else if (move == 8 && a % 5 == 0) town.stepBack(b, a % 2 == 0);
            else if (move == 8 && a % 5 == 1) town.newcomer(b);
            else if (move == 8 && a % 5 == 2) town.changeWallet(b);
            else town.advance(a, b);
            if (i % 250 == 0) _checkAccounts();
        }
        _checkAccounts();
        _checkStatements();
        _checkPanels();
        assertFalse(town.someoneGained());
        assertGt(town.outcomes(uint8(Satya.Outcome.Refuted)), 0, "refuted");
        assertGt(town.outcomes(uint8(Satya.Outcome.Upheld)), 0, "upheld");
        assertGt(town.outcomes(uint8(Satya.Outcome.Undecided)), 0, "undecided");
        assertGt(town.outcomes(uint8(Satya.Outcome.NoJury)), 0, "no jury");
        assertGt(town.outcomes(uint8(Satya.Outcome.Conceded)), 0, "conceded");
        assertGt(town.outcomes(uint8(Satya.Outcome.Dropped)), 0, "dropped");
        assertGt(town.contradictions(), 0, "contradiction");
    }

    /// @dev Nobody holds more than a full word, and what is bound is exactly what stands
    ///      behind open statements and objections.
    function _checkAccounts() private view {
        uint32 count = satya.accountCount();
        uint256[] memory expected = new uint256[](count + 1);
        for (uint64 id = 1; id <= satya.statementCount(); ++id) {
            Satya.Statement memory s = satya.statement(id);
            if (s.released) continue;
            expected[s.author] += uint256(s.stake) * 1e18;
            Satya.Backing[] memory list = satya.backings(id);
            for (uint256 k; k < list.length; ++k) {
                expected[list[k].account] += uint256(list[k].stake) * 1e18;
            }
        }
        for (uint64 c = 1; c <= satya.caseCount(); ++c) {
            Satya.Case memory k = satya.caseOf(c);
            if (k.outcome == Satya.Outcome.Open) expected[k.challenger] += uint256(k.stake) * 1e18;
        }
        for (uint32 i = 1; i <= count; ++i) {
            Satya.Account memory a = satya.account(i);
            int256 word = satya.wordOf(i);
            assertLe(word, 100 * ONE);
            assertGe(word, -100 * ONE);
            assertLe(a.bound, 100e18);
            assertEq(a.bound, expected[i]);
        }
    }

    function _checkStatements() private view {
        for (uint64 id = 1; id <= satya.statementCount(); ++id) {
            Satya.Statement memory s = satya.statement(id);
            assertEq(s.status == Satya.Status.UnderReview, s.openCase != 0);
            if (s.openCase != 0) {
                assertEq(satya.caseOf(s.openCase).statement, id);
                assertEq(uint8(satya.caseOf(s.openCase).outcome), uint8(Satya.Outcome.Open));
            }
            if (s.status == Satya.Status.Refuted || s.status == Satya.Status.Conceded) assertTrue(s.released);
        }
    }

    /// @dev Every call to a jury ends up as a vote or as a missed duty, never as both.
    function _checkPanels() private view {
        for (uint64 id = 1; id <= jury.panelCount(); ++id) {
            SatyaJury.Panel memory p = jury.panelInfo(id);
            if (p.voteFrom == 0) continue;
            assertEq(p.jurors.length, p.size);
            uint256 open;
            for (uint256 i; i < p.size; ++i) {
                (uint32 called, uint32 served, uint32 missed) = jury.recordOf(p.jurors[i]);
                assertLe(served + missed, called);
                if (jury.dutyOf(id, p.jurors[i]) != SatyaJury.Duty.Called) continue;
                ++open;
                assertFalse(jury.servedCleanly(p.jurors[i]));
            }
            if (p.verdict != SatyaJury.Verdict.Pending) assertEq(open, 0);
        }
    }
}

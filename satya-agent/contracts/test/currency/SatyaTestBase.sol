// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {Satya} from "../../src/currency/Satya.sol";
import {SatyaJury} from "../../src/currency/SatyaJury.sol";
import {MockIdentity, MockBeacon} from "../mocks/CurrencyMocks.sol";

/// @dev A small town, 16 weeks old: 20 names that make statements and 120 jury seats in every
///      season. The seats use other wallets, so nobody can see which name sits where.
abstract contract SatyaTestBase is Test {
    Satya internal satya;
    SatyaJury internal jury;
    MockIdentity internal identity;
    MockBeacon internal beacon;

    uint32 internal constant NAMES = 20;
    uint32 internal constant SEATS = 120;
    int256 internal constant ONE = 1e18;

    uint32 internal constant ALICE = 1;
    uint32 internal constant BOB = 2;
    uint32 internal constant CAROL = 3;
    uint32 internal constant DAVE = 4;

    bytes32 internal constant TEXT = keccak256("a book");
    bytes32 internal constant PROOF = keccak256("evidence");

    function setUp() public virtual {
        vm.warp(1_800_000_000);
        identity = new MockIdentity();
        beacon = new MockBeacon();
        satya = new Satya(identity, beacon);
        jury = satya.jury();
        for (uint32 i = 1; i <= NAMES; ++i) {
            _prove(i);
            vm.prank(_wallet(i));
            assertEq(satya.openAccount(), i);
        }
        identity.setSeats(SEATS);
        skip(16 weeks);
        assertTrue(jury.isReady());
    }

    function _wallet(uint32 id) internal pure returns (address) {
        return address(uint160(0x5A7A0000) + id);
    }

    function _name(uint32 id) internal pure returns (bytes32) {
        return keccak256(abi.encode("name", id));
    }

    function _prove(uint32 id) internal {
        identity.proveName(_wallet(id), _name(id), type(uint64).max);
    }

    /// @dev Show that a name served as a juror, good for the next half year.
    function _serve(uint32 id) internal {
        identity.proveService(_name(id), uint64(block.timestamp + 183 days));
        vm.prank(_wallet(id));
        satya.noteService();
    }

    function _none() internal pure returns (uint32[] memory) {
        return new uint32[](0);
    }

    function _invite(uint32 a) internal pure returns (uint32[] memory list) {
        list = new uint32[](1);
        list[0] = a;
    }

    function _opening(uint8 kind) internal pure returns (Satya.Opening memory) {
        return Satya.Opening({contentHash: TEXT, kind: kind, salt: keccak256(abi.encode("salt", kind))});
    }

    function _declare(uint32 author, uint8 stake) internal returns (uint64 id) {
        return _declareWith(author, stake, _none());
    }

    function _declareWith(uint32 author, uint8 stake, uint32[] memory invited) internal returns (uint64 id) {
        bytes32 commitment = satya.commitmentOf(_opening(1));
        vm.prank(_wallet(author));
        return satya.declare(commitment, stake, invited);
    }

    /// @dev Declare and get past the first day without being picked by lot.
    function _declareQuiet(uint32 author, uint8 stake) internal returns (uint64 id) {
        id = _declare(author, stake);
        _passFirstDay(id, false);
    }

    /// @dev Choose the beacon value so that the lot of a statement comes out as wanted.
    function _passFirstDay(uint64 id, bool picked) internal {
        Satya.Statement memory s = satya.statement(id);
        uint256 weight = uint256(s.stake) + s.backed;
        bytes32 seed = keccak256(abi.encode("lot", id));
        while (satya.isPicked(seed, id, weight) != picked) seed = keccak256(abi.encode(seed));
        uint256 due = s.at + satya.COOLING_OFF();
        beacon.force(beacon.roundAt(due + satya.BEACON_DELAY()), seed);
        vm.warp(due + 2 minutes);
        assertEq(satya.drawLot(id), picked);
    }

    function _challenge(uint32 who, uint64 id) internal returns (uint64 caseId) {
        vm.prank(_wallet(who));
        return satya.challenge(id, PROOF);
    }

    function _respond(uint64 caseId) internal {
        uint32 author = satya.statement(satya.caseOf(caseId).statement).author;
        vm.prank(_wallet(author));
        satya.respond(caseId, keccak256("drafts"));
    }

    function _panel(uint64 caseId) internal view returns (uint64) {
        return satya.caseOf(caseId).panel;
    }

    /// @dev Draw the jury of a case and let it vote: first `refuted` jurors, then `upheld`,
    ///      then `undecided`; everyone left stays away. Then settle the case.
    function _juryVotes(uint64 caseId, uint256 refuted, uint256 upheld, uint256 undecided) internal {
        _panelVotes(_panel(caseId), refuted, upheld, undecided);
        satya.settle(caseId);
    }

    function _panelVotes(uint64 panelId, uint256 refuted, uint256 upheld, uint256 undecided) internal {
        skip(2 minutes);
        assertTrue(jury.draw(panelId, 10_000));
        bytes32[] memory jurors = jury.panelInfo(panelId).jurors;
        for (uint256 i; i < jurors.length; ++i) {
            SatyaJury.Vote vote = _voteFor(i, refuted, upheld, undecided);
            if (vote == SatyaJury.Vote.None) continue;
            bytes32 sealedVote = jury.sealVote(panelId, jurors[i], vote, bytes32(i + 1));
            vm.prank(jury.keyOf(panelId, jurors[i]));
            jury.commitVote(panelId, jurors[i], sealedVote);
        }
        skip(jury.VOTE_TIME());
        for (uint256 i; i < jurors.length; ++i) {
            SatyaJury.Vote vote = _voteFor(i, refuted, upheld, undecided);
            if (vote != SatyaJury.Vote.None) jury.revealVote(panelId, jurors[i], vote, bytes32(i + 1));
        }
        skip(jury.REVEAL_TIME());
    }

    function _voteFor(uint256 i, uint256 refuted, uint256 upheld, uint256 undecided)
        private
        pure
        returns (SatyaJury.Vote)
    {
        if (i < refuted) return SatyaJury.Vote.Refuted;
        if (i < refuted + upheld) return SatyaJury.Vote.Upheld;
        if (i < refuted + upheld + undecided) return SatyaJury.Vote.Undecided;
        return SatyaJury.Vote.None;
    }

    /// @dev A fresh statement, an objection, and a jury that refutes it.
    function _getRefuted(uint32 author, uint8 stake, uint32 challenger) internal returns (uint64 id) {
        id = _declareQuiet(author, stake);
        uint64 caseId = _challenge(challenger, id);
        _respond(caseId);
        _juryVotes(caseId, 10, 5, 0);
        _expectStatus(id, Satya.Status.Refuted);
    }

    function _expectStatus(uint64 id, Satya.Status status) internal view {
        assertEq(uint8(satya.statement(id).status), uint8(status));
    }

    function _expectOutcome(uint64 caseId, Satya.Outcome outcome) internal view {
        assertEq(uint8(satya.caseOf(caseId).outcome), uint8(outcome));
    }
}

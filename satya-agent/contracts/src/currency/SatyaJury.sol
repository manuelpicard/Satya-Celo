// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ISatyaIdentity} from "../interfaces/ISatyaIdentity.sol";
import {IRandomBeacon} from "../interfaces/IRandomBeacon.sol";

/// @title SatyaJury — randomly drawn humans, one vote each
/// @author Satya stack
///
/// @notice PROTOTYPE. Not audited, not deployed.
///
///         A jury seat has no balance. One verified human holds one seat per season, every
///         seat has the same chance to be drawn, and every drawn juror has one vote. Jurors
///         are not paid, and nobody checks whether they voted with the majority: a reward
///         for agreeing would teach them to guess what others think.
///
/// @dev Seats cannot be linked to the names people make statements under. That protects
///      jurors from retaliation, and it means nobody can be barred from judging their own
///      case. The chance of that is 15 in the number of seats, and it is one vote where ten
///      are needed.
///
///      Votes are sealed first and opened later. Who is drawn depends only on a public
///      random value that nobody knows when the jury is summoned.
contract SatyaJury {
    // ============================================================ the rules

    /// @notice No jury is drawn from fewer seats than this.
    uint256 public constant MIN_SEATS = 100;
    uint256 public constant VOTE_TIME = 4 days;
    uint256 public constant REVEAL_TIME = 3 days;
    uint256 public constant GIVE_UP_TIME = 30 days;
    /// @notice Distance to the random value that decides a draw, so that nobody can already
    ///         know it because a block carries a slightly old timestamp.
    uint256 public constant BEACON_DELAY = 1 minutes;

    // ================================================================ types

    enum Vote {
        None,
        Refuted,
        Upheld,
        Undecided
    }

    enum Verdict {
        Pending,
        Refuted,
        Upheld,
        Undecided,
        NoJury // none could be drawn, or too few came for any verdict
    }

    enum Duty {
        None,
        Called,
        Done
    }

    struct Panel {
        uint8 size;
        uint8 toRefute; // votes needed, counted from all who were drawn
        uint8 toUphold;
        uint8 votesRefuted;
        uint8 votesUpheld;
        uint8 votesUndecided;
        Verdict verdict;
        uint40 summonedAt;
        uint40 voteFrom; // 0 = not complete yet
        uint64 notAgain; // an earlier panel whose members are not drawn again
        // --
        uint32 season;
        uint32 seats; // the draw is among the seats 0 to `seats - 1` of that season
        uint32 cursor;
        // --
        bytes32[] jurors;
    }

    struct Ballot {
        bytes32 sealedVote;
        uint32 index; // of the seat in its season
        Duty duty;
    }

    /// @notice What a seat did in its season.
    struct Record {
        uint32 called;
        uint32 served;
        uint32 missed;
    }

    // ============================================================== storage

    /// @notice The only contract that may summon a jury.
    address public immutable court;
    ISatyaIdentity public immutable identity;
    IRandomBeacon public immutable beacon;

    uint64 public panelCount;

    mapping(uint64 panelId => Panel) private _panels;
    mapping(uint64 panelId => mapping(bytes32 seat => Ballot)) private _ballots;
    mapping(bytes32 seat => Record) public recordOf;

    // =============================================================== events

    event Summoned(uint64 indexed panelId, uint8 size, uint32 season);
    event Seated(uint64 indexed panelId, bytes32[] jurors);
    event VoteSealed(uint64 indexed panelId, bytes32 indexed seat);
    event VoteOpened(uint64 indexed panelId, bytes32 indexed seat, Vote vote);
    event DutyMissed(uint64 indexed panelId, bytes32 indexed seat);
    event Concluded(uint64 indexed panelId, Verdict verdict);

    // =============================================================== errors

    error NotTheCourt();
    error UnknownPanel();
    error PanelClosed();
    error AlreadySeated();
    error BeaconPending();
    error TooEarly();
    error TooLate();
    error NotCalled();
    error NotYourSeat();
    error AlreadyVoted();
    error InvalidVote();

    constructor(ISatyaIdentity identity_, IRandomBeacon beacon_) {
        court = msg.sender;
        identity = identity_;
        beacon = beacon_;
    }

    // =============================================================== panels

    /// @notice Summon a jury from this season's seats. Its members are drawn with a random
    ///         value that is published only after this moment.
    /// @param notAgain an earlier panel in the same matter, 0 if there is none. Its members
    ///        are recognised within the same season only.
    function summon(uint8 size, uint8 toRefute, uint8 toUphold, uint64 notAgain) external returns (uint64 id) {
        if (msg.sender != court) revert NotTheCourt();
        id = ++panelCount;
        Panel storage p = _panels[id];
        p.size = size;
        p.toRefute = toRefute;
        p.toUphold = toUphold;
        p.summonedAt = uint40(block.timestamp);
        p.notAgain = notAgain;
        p.season = identity.seasonNow();
        p.seats = identity.seatCount(p.season);
        emit Summoned(id, size, p.season);
    }

    /// @notice The matter was closed before the jury sat.
    function dismiss(uint64 panelId) external {
        if (msg.sender != court) revert NotTheCourt();
        Panel storage p = _pending(panelId);
        if (p.voteFrom != 0) revert AlreadySeated();
        _conclude(panelId, p, Verdict.NoJury);
    }

    /// @notice Draw the jurors. Anyone may call this, in several steps if need be; the
    ///         result is the same.
    function draw(uint64 panelId, uint256 steps) external returns (bool seated) {
        Panel storage p = _pending(panelId);
        if (p.voteFrom != 0) revert AlreadySeated();
        bytes32 seed = beacon.randomness(beacon.roundAt(p.summonedAt + BEACON_DELAY));
        if (seed == bytes32(0)) revert BeaconPending();

        uint256 cursor = p.cursor;
        uint256 limit = uint256(p.seats) * 30;
        while (steps != 0 && cursor < limit && p.jurors.length < p.size) {
            uint32 index = uint32(uint256(keccak256(abi.encode(seed, panelId, cursor))) % p.seats);
            (bytes32 seat,) = identity.seatAt(p.season, index);
            ++cursor;
            --steps;
            if (_canServe(panelId, p.notAgain, seat)) {
                _ballots[panelId][seat] = Ballot({sealedVote: 0, index: index, duty: Duty.Called});
                p.jurors.push(seat);
            }
        }
        p.cursor = uint32(cursor);

        if (p.jurors.length == p.size) {
            p.voteFrom = uint40(block.timestamp);
            for (uint256 i; i < p.size; ++i) {
                ++recordOf[p.jurors[i]].called;
            }
            emit Seated(panelId, p.jurors);
            return true;
        }
        // Every seat came up about 30 times: there are not enough people for this jury.
        if (cursor >= limit) _conclude(panelId, p, Verdict.NoJury);
    }

    /// @notice Cast a sealed vote: `sealVote(panelId, seat, vote, salt)`.
    function commitVote(uint64 panelId, bytes32 seat, bytes32 sealedVote) external {
        Panel storage p = _pending(panelId);
        if (p.voteFrom == 0) revert TooEarly();
        if (block.timestamp >= p.voteFrom + VOTE_TIME) revert TooLate();
        Ballot storage b = _ballots[panelId][seat];
        if (b.duty != Duty.Called) revert NotCalled();
        if (keyOf(panelId, seat) != msg.sender) revert NotYourSeat();
        if (b.sealedVote != bytes32(0)) revert AlreadyVoted();
        if (sealedVote == bytes32(0)) revert InvalidVote();
        b.sealedVote = sealedVote;
        emit VoteSealed(panelId, seat);
    }

    /// @notice Open a sealed vote. Anyone who knows the salt may do it for the juror.
    function revealVote(uint64 panelId, bytes32 seat, Vote vote, bytes32 salt) external {
        Panel storage p = _pending(panelId);
        if (p.voteFrom == 0 || block.timestamp < p.voteFrom + VOTE_TIME) revert TooEarly();
        if (block.timestamp >= p.voteFrom + VOTE_TIME + REVEAL_TIME) revert TooLate();
        Ballot storage b = _ballots[panelId][seat];
        if (b.duty != Duty.Called) revert NotCalled();
        if (vote == Vote.None || b.sealedVote != sealVote(panelId, seat, vote, salt)) revert InvalidVote();
        b.duty = Duty.Done;
        ++recordOf[seat].served;
        if (vote == Vote.Refuted) ++p.votesRefuted;
        else if (vote == Vote.Upheld) ++p.votesUpheld;
        else ++p.votesUndecided;
        emit VoteOpened(panelId, seat, vote);
    }

    /// @notice Count the votes. A missing vote counts for neither side. If no jury could be
    ///         seated for 30 days, for instance because the random beacon is gone, there is
    ///         no verdict. Calling this again returns the same result.
    function conclude(uint64 panelId) external returns (Verdict verdict) {
        Panel storage p = _panels[panelId];
        if (p.summonedAt == 0) revert UnknownPanel();
        if (p.verdict != Verdict.Pending) return p.verdict;

        if (p.voteFrom == 0) {
            if (block.timestamp < p.summonedAt + GIVE_UP_TIME) revert TooEarly();
            verdict = Verdict.NoJury;
        } else {
            if (block.timestamp < p.voteFrom + VOTE_TIME + REVEAL_TIME) revert TooEarly();
            _noteMissing(panelId, p);
            uint256 votes = uint256(p.votesRefuted) + p.votesUpheld + p.votesUndecided;
            if (p.votesRefuted >= p.toRefute) verdict = Verdict.Refuted;
            else if (p.votesUpheld >= p.toUphold) verdict = Verdict.Upheld;
            else if (votes < p.toUphold) verdict = Verdict.NoJury;
            else verdict = Verdict.Undecided;
        }
        _conclude(panelId, p, verdict);
    }

    // ================================================================ views

    /// @notice Whether this season has enough seats to draw a jury from.
    function isReady() external view returns (bool) {
        return identity.seatCount(identity.seasonNow()) >= MIN_SEATS;
    }

    /// @notice True once the jurors are drawn, or once there is no need for them any more.
    function isSeated(uint64 panelId) external view returns (bool) {
        return _panels[panelId].voteFrom != 0 || _panels[panelId].verdict != Verdict.Pending;
    }

    /// @notice True if the seat answered every call and none is still open. Whoever was
    ///         never drawn was available all the same. The identity layer reads this before
    ///         it counts a season as service.
    /// @dev Says nothing about whether such a seat exists. The identity layer knows that.
    function servedCleanly(bytes32 seat) external view returns (bool) {
        return recordOf[seat].called == recordOf[seat].served;
    }

    function panelInfo(uint64 panelId) external view returns (Panel memory) {
        return _panels[panelId];
    }

    function dutyOf(uint64 panelId, bytes32 seat) external view returns (Duty) {
        return _ballots[panelId][seat].duty;
    }

    /// @notice The wallet that votes for a drawn seat.
    function keyOf(uint64 panelId, bytes32 seat) public view returns (address key) {
        (, key) = identity.seatAt(_panels[panelId].season, _ballots[panelId][seat].index);
    }

    function sealVote(uint64 panelId, bytes32 seat, Vote vote, bytes32 salt) public pure returns (bytes32) {
        return keccak256(abi.encode(panelId, seat, vote, salt));
    }

    // ============================================================= internal

    function _pending(uint64 panelId) private view returns (Panel storage p) {
        p = _panels[panelId];
        if (p.summonedAt == 0) revert UnknownPanel();
        if (p.verdict != Verdict.Pending) revert PanelClosed();
    }

    /// @dev Whoever missed a jury this season is not drawn again: they have nothing left to
    ///      lose, and an empty chair helps nobody.
    function _canServe(uint64 panelId, uint64 notAgain, bytes32 seat) private view returns (bool) {
        if (_ballots[panelId][seat].duty != Duty.None) return false;
        if (notAgain != 0 && _ballots[notAgain][seat].duty != Duty.None) return false;
        return recordOf[seat].missed == 0;
    }

    function _noteMissing(uint64 panelId, Panel storage p) private {
        uint256 size = p.size;
        for (uint256 i; i < size; ++i) {
            bytes32 seat = p.jurors[i];
            Ballot storage b = _ballots[panelId][seat];
            if (b.duty != Duty.Called) continue;
            b.duty = Duty.Done;
            ++recordOf[seat].missed;
            emit DutyMissed(panelId, seat);
        }
    }

    function _conclude(uint64 panelId, Panel storage p, Verdict verdict) private {
        p.verdict = verdict;
        emit Concluded(panelId, verdict);
    }
}

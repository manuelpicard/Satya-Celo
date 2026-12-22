// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ISatyaIdentity} from "../interfaces/ISatyaIdentity.sol";
import {IRandomBeacon} from "../interfaces/IRandomBeacon.sol";
import {SatyaJury} from "./SatyaJury.sol";

/// @title Satya — a currency for a person's word
/// @author Satya stack
///
/// @notice PROTOTYPE. Not audited, not deployed.
///
///         Satya cannot be bought, sold or sent. Behind every account is a verified human,
///         and no account ever holds more than 100 Satya: one full word. Whoever makes a
///         statement puts a part of that word behind it. If the statement is refuted, the
///         stake is gone, and nobody receives it. Time is the only thing that creates
///         Satya.
///
///         The contract does not know what is true. It records who stands behind a
///         statement, with how much, and what randomly drawn humans made of the evidence.
///         Satya never count as votes; the jury does not even have any.
///
/// @dev The rules in the order a statement meets them:
///       - `declare`      binds 1 to 100 Satya for 30 days. On-chain there is only a
///                        salted commitment, never the content or its hash.
///       - first day      people the author invited may back it with their own word.
///       - `drawLot`      every bound Satya is one lot out of 500. A drawn statement is
///                        reviewed although nobody objected. Because the chance grows
///                        with the stake, splitting a lie into small ones does not help.
///       - `challenge`    anyone may object for three years, at a stake of their own.
///       - `withdraw`     correcting oneself before that is free, but stays visible.
///       - jury           after a lot, 5 humans look first. They can clear a statement,
///                        but only 10 out of 15 can refute it. A missing vote counts for
///                        neither side.
///       - `settle`       1st refutation: the stake. 2nd within three years: everything.
///                        3rd: minus 100, about a year of silence. Conceding halves it.
///
///      There is no owner, no pause, no upgrade and no way to mint. The parameters are
///      constants; different rules mean a different contract.
contract Satya {
    // ============================================================ the rules

    string public constant name = "Satya";
    string public constant symbol = "SATYA";
    uint8 public constant decimals = 18;

    int256 internal constant ONE = 1e18;

    /// @notice One full word. No account ever holds more.
    int256 public constant FULL_WORD = 100 * ONE;
    /// @notice Where an account settles unless its human also serves as a juror.
    int256 public constant HALF_WORD = 50 * ONE;
    int256 public constant START = 20 * ONE;
    /// @notice A debt never gets deeper than this, so nobody is silenced forever. A human who
    ///         comes back under a new name starts here, or a new name would undo any penalty.
    int256 public constant DEEPEST_DEBT = -100 * ONE;
    int256 public constant DRIFT_PER_WEEK = 2 * ONE;

    uint256 public constant COOLING_OFF = 1 days;
    uint256 public constant LOCK = 30 days;
    /// @notice How long a statement can be challenged, and how long strikes are remembered.
    uint256 public constant LIABILITY = 3 * 365 days;
    uint256 public constant LOTS = 500;
    /// @notice Distance to the random value that decides a lot, so that nobody can already
    ///         know it because a block carries a slightly old timestamp.
    uint256 public constant BEACON_DELAY = 1 minutes;
    uint256 public constant MAX_BACKERS = 10;

    /// @notice Stake for a first objection, in whole Satya. It doubles with every further
    ///         objection against the same statement, up to `MAX_OBJECTION_STAKE`. That stays
    ///         below half a word: nobody can price ordinary people out of objecting.
    uint256 public constant OBJECTION_STAKE = 10;
    uint256 public constant MAX_OBJECTION_STAKE = 40;

    uint256 public constant RESPONSE_TIME = 14 days;
    /// @notice A strike keeps the account at half a word for this long, juror or not.
    uint256 public constant REFUTED_PAUSE = 365 days;
    uint256 public constant CONCEDED_PAUSE = 183 days;
    /// @notice How far ahead a proof of jury service counts at most.
    uint256 public constant SERVICE_AHEAD = 183 days;

    uint8 public constant FIRST_LOOK = 5;
    uint8 public constant FIRST_LOOK_NEEDED = 3;
    uint8 public constant JURY = 15;
    uint8 public constant JURY_NEEDED = 10;

    /// @notice Statement kinds that exclude each other for one and the same content.
    uint8 public constant BY_ME_WITHOUT_AI = 1;
    uint8 public constant BY_ME_WITH_AI = 2;
    uint8 public constant MADE_BY_AI = 3;

    // ================================================================ types

    struct Account {
        int128 word; // free + bound, as of `syncedAt`; below zero it is a debt
        uint128 bound; // tied up in statements, backings and objections
        // --
        bytes32 name;
        // --
        uint40 openedAt;
        uint40 syncedAt;
        uint40 servesUntil; // jury service shown up to here
        bool restarted; // this human had other names before
        uint40 halfWordUntil; // after a strike
        uint40 lastStrikeAt;
        uint40 strikeBeforeAt;
        // --
        uint32 statements;
        uint32 withdrawn;
        uint32 conceded;
        uint32 refuted;
        uint32 reviewed; // came through a review by lot
    }

    enum Status {
        None,
        Standing, // nobody has refuted it; that is not the same as true
        UnderReview,
        Withdrawn,
        Conceded,
        Refuted
    }

    struct Statement {
        uint32 author;
        uint40 at;
        uint8 stake; // whole Satya
        uint16 backed; // whole Satya, all active backers together
        Status status;
        bool lotDrawn;
        bool reviewed; // was picked by lot and came through
        bool released;
        uint8 objections;
        uint64 openCase;
        // --
        bytes32 commitment;
    }

    struct Backing {
        uint32 account;
        uint8 stake; // 0 = invited, but not (yet) backing
        bool takenBack;
    }

    /// @notice What the commitment of a statement stands for. This stays off-chain; whoever
    ///         holds the opening can check the seal.
    struct Opening {
        bytes32 contentHash;
        uint8 kind;
        bytes32 salt;
    }

    enum Outcome {
        Open,
        Refuted,
        Upheld,
        Undecided,
        NoJury, // nobody decided anything, so nobody loses anything
        Conceded,
        Dropped
    }

    struct Case {
        uint64 statement;
        uint32 challenger; // 0 = picked by lot
        uint8 stake;
        bool fullJury;
        Outcome outcome;
        uint40 openedAt;
        uint64 panel; // 0 = no jury summoned yet
        // --
        bytes32 evidence;
        bytes32 response;
    }

    // ============================================================== storage

    ISatyaIdentity public immutable identity;
    IRandomBeacon public immutable beacon;
    SatyaJury public immutable jury;

    uint32 public accountCount;
    uint64 public statementCount;
    uint64 public caseCount;

    /// @dev Accounts belong to names, never to wallets. Which wallet speaks for a name is
    ///      up to the identity layer, so a lost wallet loses nothing, and a sold account can
    ///      always be taken back by the human behind it.
    mapping(bytes32 name => uint32 account) public accountOf;

    mapping(uint32 account => Account) private _accounts;
    mapping(uint64 statement => Statement) private _statements;
    mapping(uint64 statement => Backing[]) private _backings;
    mapping(uint64 caseId => Case) private _cases;

    // =============================================================== events

    event AccountOpened(uint32 indexed account, bool restarted);
    event ServiceNoted(uint32 indexed account, uint256 until);
    event Lost(uint32 indexed account, uint256 amount);

    event Declared(uint64 indexed statement, uint32 indexed author, uint8 stake, bytes32 commitment);
    event Backed(uint64 indexed statement, uint32 indexed backer, uint8 stake);
    event BackingTakenBack(uint64 indexed statement, uint32 indexed backer);
    event Withdrawn(uint64 indexed statement);
    event LotDrawn(uint64 indexed statement, bool picked);
    event Released(uint64 indexed statement);
    event ContradictionProven(uint64 indexed statementA, uint64 indexed statementB);

    event CaseOpened(uint64 indexed caseId, uint64 indexed statement, uint32 challenger, uint8 stake, bytes32 evidence);
    event Responded(uint64 indexed caseId, bytes32 response);
    event JurySummoned(uint64 indexed caseId, uint64 indexed panel, uint8 size);
    event CaseClosed(uint64 indexed caseId, uint64 indexed statement, Outcome outcome);

    // =============================================================== errors

    error InvalidConfig();
    error NoFreshHumanProof();
    error NoAccount();
    error AlreadyOpen(uint32 account);
    error NotServing();
    error HalfWordOnly(uint256 until);

    error BadStake();
    error NotEnoughFree();
    error EmptyCommitment();
    error UnknownStatement();
    error NotStanding();
    error NotYourStatement();
    error InvolvedYourself();
    error TooManyBackers();
    error NotInvited();
    error NotBacking();
    error DrawLotFirst();
    error LotAlreadyDrawn();
    error StillBound();
    error AlreadyReleased();
    error NotContradictory();

    error TooEarly();
    error TooLate();
    error BeaconPending();
    error JuryNotReady();
    error UnknownCase();
    error CaseIsClosed();
    error AlreadyResponded();
    error Unanswered();
    error NotYourObjection();
    error NoJuryYet();
    error JuryAlreadySummoned();
    error JuryAlreadySeated();

    // ========================================================== constructor

    constructor(ISatyaIdentity identity_, IRandomBeacon beacon_) {
        if (address(identity_) == address(0) || address(beacon_) == address(0)) revert InvalidConfig();
        identity = identity_;
        beacon = beacon_;
        jury = new SatyaJury(identity_, beacon_);
    }

    // ============================================================= accounts

    /// @notice Open the one account a name can have. It starts with 20 Satya. Someone who had
    ///         other names before and left them behind starts at minus 100 instead.
    function openAccount() external returns (uint32 id) {
        bytes32 name_ = _freshName();
        if (accountOf[name_] != 0) revert AlreadyOpen(accountOf[name_]);
        id = ++accountCount;
        accountOf[name_] = id;

        Account storage a = _accounts[id];
        a.name = name_;
        a.restarted = identity.isRestart(name_);
        a.word = int128(a.restarted ? DEEPEST_DEBT : START);
        a.openedAt = uint40(block.timestamp);
        a.syncedAt = uint40(block.timestamp);
        emit AccountOpened(id, a.restarted);
    }

    /// @notice Whoever served as a juror may grow to a full word instead of half a word. The
    ///         identity layer proves the service without saying which seat it was. The proof
    ///         runs out, so it has to be renewed.
    function noteService() external {
        uint32 me = _me();
        _sync(me);
        Account storage a = _accounts[me];
        if (a.halfWordUntil > block.timestamp) revert HalfWordOnly(a.halfWordUntil);
        uint256 until = identity.servesUntil(a.name);
        if (until <= block.timestamp) revert NotServing();
        if (until > block.timestamp + SERVICE_AHEAD) until = block.timestamp + SERVICE_AHEAD;
        a.servesUntil = uint40(until);
        emit ServiceNoted(me, until);
    }

    // =========================================================== statements

    /// @notice Make a statement and put `stake` whole Satya behind it.
    /// @param commitment `commitmentOf(opening)`. Keep the opening: it is the seal. Without
    ///        its random salt, nobody can tell what this entry was about.
    /// @param invited accounts that may back it. Nobody can be backed against their will:
    ///        more stake also means a higher chance of being reviewed.
    function declare(bytes32 commitment, uint8 stake, uint32[] calldata invited) external returns (uint64 id) {
        uint32 me = _speaker();
        if (commitment == bytes32(0)) revert EmptyCommitment();
        if (invited.length > MAX_BACKERS) revert TooManyBackers();
        _bind(me, stake);

        id = ++statementCount;
        Statement storage s = _statements[id];
        s.author = me;
        s.at = uint40(block.timestamp);
        s.stake = stake;
        s.status = Status.Standing;
        s.commitment = commitment;
        ++_accounts[me].statements;
        for (uint256 i; i < invited.length; ++i) {
            _backings[id].push(Backing({account: invited[i], stake: 0, takenBack: false}));
        }
        emit Declared(id, me, stake, commitment);
    }

    /// @notice Stand behind somebody else's statement with your own word. Possible on the
    ///         first day only, because the lot counts everything that is bound.
    function back(uint64 id, uint8 stake) external {
        Statement storage s = _standing(id);
        if (block.timestamp >= s.at + COOLING_OFF) revert TooLate();
        uint32 me = _speaker();
        if (_isInvolved(id, s, me)) revert InvolvedYourself();
        Backing[] storage list = _backings[id];
        for (uint256 i; i < list.length; ++i) {
            if (list[i].account == me) {
                _bind(me, stake);
                list[i].stake = stake;
                s.backed += stake;
                emit Backed(id, me, stake);
                return;
            }
        }
        revert NotInvited();
    }

    /// @notice Correct yourself before anyone objects. It costs nothing, stays visible, and
    ///         the stake stays bound until its 30 days are over.
    function withdraw(uint64 id) external {
        Statement storage s = _standing(id);
        uint32 me = _me();
        if (s.author != me) revert NotYourStatement();
        _requireLotSettled(s);
        s.status = Status.Withdrawn;
        ++_accounts[me].withdrawn;
        emit Withdrawn(id);
    }

    /// @notice Stop backing a statement before anyone objects. Same terms as `withdraw`.
    function takeBack(uint64 id) external {
        Statement storage s = _standing(id);
        uint32 me = _me();
        _requireLotSettled(s);
        Backing[] storage list = _backings[id];
        for (uint256 i; i < list.length; ++i) {
            if (list[i].account == me && list[i].stake != 0 && !list[i].takenBack) {
                list[i].takenBack = true;
                s.backed -= list[i].stake;
                emit BackingTakenBack(id, me);
                return;
            }
        }
        revert NotBacking();
    }

    /// @notice After the first day, anyone may read the lot of a statement. Its chance to be
    ///         picked is the stake, backers included, out of 500.
    function drawLot(uint64 id) external returns (bool picked) {
        Statement storage s = _standing(id);
        if (s.lotDrawn) revert LotAlreadyDrawn();
        uint256 due = s.at + COOLING_OFF;
        if (block.timestamp < due) revert TooEarly();
        if (block.timestamp >= s.at + LOCK) revert TooLate();
        bytes32 seed = beacon.randomness(beacon.roundAt(due + BEACON_DELAY));
        if (seed == bytes32(0)) revert BeaconPending();

        s.lotDrawn = true;
        picked = jury.isReady() && isPicked(seed, id, uint256(s.stake) + s.backed);
        emit LotDrawn(id, picked);
        if (picked) _openCase(id, s, 0, 0, bytes32(0));
    }

    /// @notice Free the stakes of a statement once its 30 days are over. Liability goes on:
    ///         if it is refuted later, the loss is taken from the account anyway.
    function release(uint64 id) external {
        Statement storage s = _statements[id];
        if (s.status == Status.None) revert UnknownStatement();
        if (s.released) revert AlreadyReleased();
        if (s.status == Status.UnderReview || block.timestamp < s.at + LOCK) revert StillBound();
        _release(id, s);
    }

    /// @notice The one lie that needs no jury: the same person said two things about the
    ///         same content that exclude each other. Both stakes are lost, as one strike.
    /// @dev To correct a statement, withdraw it before declaring the right one.
    function proveContradiction(uint64 idA, Opening calldata a, uint64 idB, Opening calldata b) external {
        Statement storage sa = _standing(idA);
        Statement storage sb = _standing(idB);
        if (idA == idB || sa.author != sb.author) revert NotContradictory();
        if (sa.commitment != commitmentOf(a) || sb.commitment != commitmentOf(b)) revert NotContradictory();
        if (a.contentHash != b.contentHash || a.kind == b.kind) revert NotContradictory();
        if (!_isOriginKind(a.kind) || !_isOriginKind(b.kind)) revert NotContradictory();
        _requireLiable(sa);
        _requireLiable(sb);

        uint32 author = sa.author;
        uint256 stake = uint256(sa.stake) + sb.stake;
        _fall(idA, sa, Status.Refuted);
        _fall(idB, sb, Status.Refuted);
        _accounts[author].refuted += 2;
        _strike(author, stake, false);
        emit ContradictionProven(idA, idB);
    }

    // ================================================================ cases

    /// @notice Object to a statement. Whoever turns out to be right gets the stake back. It is
    ///         lost if the jury finds the objection unfounded, and half of it if nothing can
    ///         be settled. There is nothing to win: a lie must never pay, not even for the
    ///         person who uncovers it, or people would start planting them.
    /// @dev Objector and author may be the same human under two names, and nobody can see
    ///      that. So an objection that does not bring the statement down always costs
    ///      something, unless no jury came together at all.
    /// @param evidence salted hash of the evidence, which goes to the jury off-chain
    function challenge(uint64 id, bytes32 evidence) external returns (uint64 caseId) {
        Statement storage s = _standing(id);
        _requireLiable(s);
        // Otherwise a friend could shield a picked statement with a weak objection.
        _requireLotSettled(s);
        if (evidence == bytes32(0)) revert EmptyCommitment();
        if (!jury.isReady()) revert JuryNotReady();
        uint32 me = _speaker();
        if (_isInvolved(id, s, me)) revert InvolvedYourself();

        uint8 stake = objectionStake(s.objections);
        _bind(me, stake);
        if (s.objections < type(uint8).max) ++s.objections;
        return _openCase(id, s, me, stake, evidence);
    }

    /// @notice The author answers with evidence of their own. That summons the jury.
    function respond(uint64 caseId, bytes32 response) external {
        Case storage c = _open(caseId);
        if (_statements[c.statement].author != _me()) revert NotYourStatement();
        if (c.response != bytes32(0)) revert AlreadyResponded();
        if (response == bytes32(0)) revert EmptyCommitment();
        if (block.timestamp >= c.openedAt + RESPONSE_TIME) revert TooLate();
        c.response = response;
        emit Responded(caseId, response);
        _summon(caseId, c);
    }

    /// @notice After an objection the author may stay silent. Then anyone can summon the jury
    ///         once 14 days are over; the objector has to convince it anyway.
    function summonJury(uint64 caseId) external {
        Case storage c = _open(caseId);
        if (c.panel != 0) revert JuryAlreadySummoned();
        if (block.timestamp < c.openedAt + RESPONSE_TIME) revert TooEarly();
        if (c.challenger == 0) revert Unanswered();
        _summon(caseId, c);
    }

    /// @notice A statement was picked by lot and its author showed nothing for 14 days. That
    ///         counts as conceded.
    function closeUnanswered(uint64 caseId) external {
        Case storage c = _open(caseId);
        if (c.challenger != 0 || c.response != bytes32(0)) revert AlreadyResponded();
        if (block.timestamp < c.openedAt + RESPONSE_TIME) revert TooEarly();
        _close(caseId, c, Outcome.Conceded);
    }

    /// @notice The author admits it. Loss and consequences are half of a refutation.
    function concede(uint64 caseId) external {
        Case storage c = _open(caseId);
        if (_statements[c.statement].author != _me()) revert NotYourStatement();
        _dismissJury(c);
        _close(caseId, c, Outcome.Conceded);
    }

    /// @notice The objector steps back, for half of their stake.
    function dropObjection(uint64 caseId) external {
        Case storage c = _open(caseId);
        if (c.challenger == 0 || c.challenger != _me()) revert NotYourObjection();
        _dismissJury(c);
        _close(caseId, c, Outcome.Dropped);
    }

    /// @notice Apply what the jury decided. If the five of the first look have doubts, this
    ///         summons the full jury instead.
    function settle(uint64 caseId) external {
        Case storage c = _open(caseId);
        if (c.panel == 0) revert NoJuryYet();
        SatyaJury.Verdict verdict = jury.conclude(c.panel);
        if (verdict == SatyaJury.Verdict.Upheld) {
            _close(caseId, c, Outcome.Upheld);
        } else if (!c.fullJury) {
            c.fullJury = true;
            _summon(caseId, c);
        } else if (verdict == SatyaJury.Verdict.Refuted) {
            _close(caseId, c, Outcome.Refuted);
        } else {
            _close(caseId, c, verdict == SatyaJury.Verdict.NoJury ? Outcome.NoJury : Outcome.Undecided);
        }
    }

    // ================================================================ views

    /// @notice Free Satya of the name a wallet speaks for, so that ordinary wallet apps can
    ///         show it.
    function balanceOf(address wallet) external view returns (uint256) {
        (bytes32 name_,) = identity.nameOf(wallet);
        int256 free = freeOf(accountOf[name_]);
        return free > 0 ? uint256(free) : 0;
    }

    /// @notice Everything an account holds right now, bound units included.
    function wordOf(uint32 id) public view returns (int256) {
        return _wordNow(_accounts[id]);
    }

    /// @notice What an account can put behind a new statement right now.
    function freeOf(uint32 id) public view returns (int256) {
        Account storage a = _accounts[id];
        return _wordNow(a) - int256(uint256(a.bound));
    }

    /// @notice The most Satya that could exist with today's accounts.
    function maxSupply() external view returns (uint256) {
        return uint256(accountCount) * uint256(FULL_WORD);
    }

    function account(uint32 id) external view returns (Account memory) {
        return _accounts[id];
    }

    function statement(uint64 id) external view returns (Statement memory) {
        return _statements[id];
    }

    function backings(uint64 id) external view returns (Backing[] memory) {
        return _backings[id];
    }

    function caseOf(uint64 caseId) external view returns (Case memory) {
        return _cases[caseId];
    }

    function commitmentOf(Opening calldata o) public pure returns (bytes32) {
        return keccak256(abi.encode(o.contentHash, o.kind, o.salt));
    }

    function isPicked(bytes32 seed, uint64 id, uint256 stake) public pure returns (bool) {
        return uint256(keccak256(abi.encode(seed, id))) % LOTS < stake;
    }

    function objectionStake(uint256 earlierObjections) public pure returns (uint8) {
        if (earlierObjections >= 2) return uint8(MAX_OBJECTION_STAKE);
        return uint8(OBJECTION_STAKE << earlierObjections);
    }

    // ============================================================= internal

    /// @dev The caller's account, without asking for a fresh proof. Defending yourself must
    ///      not depend on renewing a passport scan in time.
    function _me() private view returns (uint32 id) {
        (bytes32 name_,) = identity.nameOf(msg.sender);
        id = accountOf[name_];
        if (id == 0) revert NoAccount();
    }

    /// @dev The caller's account, for everything that puts new weight into the world.
    function _speaker() private view returns (uint32 id) {
        id = accountOf[_freshName()];
        if (id == 0) revert NoAccount();
    }

    function _freshName() private view returns (bytes32 name_) {
        uint64 validUntil;
        (name_, validUntil) = identity.nameOf(msg.sender);
        if (name_ == bytes32(0) || validUntil < block.timestamp) revert NoFreshHumanProof();
    }

    /// @dev The word drifts by 2 Satya a week: towards 100 for as long as jury service is
    ///      shown, towards 50 after that.
    function _wordNow(Account storage a) private view returns (int256 word) {
        if (a.openedAt == 0) return 0;
        word = a.word;
        uint256 from = a.syncedAt;
        if (a.servesUntil > from) {
            uint256 end = a.servesUntil < block.timestamp ? a.servesUntil : block.timestamp;
            word = _drift(word, FULL_WORD, end - from);
            from = end;
        }
        word = _drift(word, HALF_WORD, block.timestamp - from);
    }

    function _drift(int256 word, int256 target, uint256 time) private pure returns (int256) {
        int256 step = DRIFT_PER_WEEK * int256(time) / 1 weeks;
        if (word < target) return word + step < target ? word + step : target;
        return word - step > target ? word - step : target;
    }

    function _sync(uint32 id) private {
        Account storage a = _accounts[id];
        a.word = int128(_wordNow(a));
        a.syncedAt = uint40(block.timestamp);
    }

    function _bind(uint32 id, uint8 stake) private {
        if (stake == 0 || int256(uint256(stake)) * ONE > FULL_WORD) revert BadStake();
        _sync(id);
        Account storage a = _accounts[id];
        int256 amount = int256(uint256(stake)) * ONE;
        if (int256(a.word) - int256(uint256(a.bound)) < amount) revert NotEnoughFree();
        a.bound += uint128(uint256(amount));
    }

    function _unbind(uint32 id, uint256 stake) private {
        _accounts[id].bound -= uint128(stake * uint256(ONE));
    }

    /// @dev Units that are lost are gone. There is no function that credits an account.
    function _lose(uint32 id, int256 newWord) private {
        Account storage a = _accounts[id];
        if (newWord < DEEPEST_DEBT) newWord = DEEPEST_DEBT;
        int256 amount = int256(a.word) - newWord;
        if (amount <= 0) return;
        a.word = int128(newWord);
        emit Lost(id, uint256(amount));
    }

    function _loseStake(uint32 id, uint256 stake, bool half) private {
        _sync(id);
        int256 amount = int256(stake) * ONE;
        _lose(id, int256(_accounts[id].word) - (half ? amount / 2 : amount));
    }

    /// @dev 1st strike: the stake. 2nd within three years: everything. 3rd: minus 100.
    function _strike(uint32 id, uint256 stake, bool half) private {
        _sync(id);
        Account storage a = _accounts[id];
        int256 word = a.word;
        int256 target = word - int256(stake) * ONE;
        if (_isRemembered(a.strikeBeforeAt)) target = DEEPEST_DEBT;
        else if (_isRemembered(a.lastStrikeAt) && target > 0) target = 0;
        if (target < DEEPEST_DEBT) target = DEEPEST_DEBT;
        if (half) target = word - (word - target) / 2;

        a.strikeBeforeAt = a.lastStrikeAt;
        a.lastStrikeAt = uint40(block.timestamp);
        a.servesUntil = 0;
        uint256 until = block.timestamp + (half ? CONCEDED_PAUSE : REFUTED_PAUSE);
        if (until > a.halfWordUntil) a.halfWordUntil = uint40(until);
        _lose(id, target);
    }

    function _isRemembered(uint256 strikeAt) private view returns (bool) {
        return strikeAt != 0 && block.timestamp < strikeAt + LIABILITY;
    }

    function _standing(uint64 id) private view returns (Statement storage s) {
        s = _statements[id];
        if (s.status == Status.None) revert UnknownStatement();
        if (s.status != Status.Standing) revert NotStanding();
    }

    function _requireLiable(Statement storage s) private view {
        if (block.timestamp < s.at + COOLING_OFF) revert TooEarly();
        if (block.timestamp >= s.at + LIABILITY) revert TooLate();
    }

    /// @dev Once the lot has fallen it must be read before anyone can step back, or a picked
    ///      statement could be pulled out of its review.
    function _requireLotSettled(Statement storage s) private view {
        bool lotHasFallen = block.timestamp >= s.at + COOLING_OFF && block.timestamp < s.at + LOCK;
        if (lotHasFallen && !s.lotDrawn) revert DrawLotFirst();
    }

    function _isOriginKind(uint8 kind) private pure returns (bool) {
        return kind >= BY_ME_WITHOUT_AI && kind <= MADE_BY_AI;
    }

    function _isInvolved(uint64 id, Statement storage s, uint32 who) private view returns (bool) {
        if (s.author == who) return true;
        Backing[] storage list = _backings[id];
        for (uint256 i; i < list.length; ++i) {
            if (list[i].account == who && list[i].stake != 0) return true;
        }
        return false;
    }

    function _release(uint64 id, Statement storage s) private {
        s.released = true;
        _unbind(s.author, s.stake);
        Backing[] storage list = _backings[id];
        for (uint256 i; i < list.length; ++i) {
            _unbind(list[i].account, list[i].stake);
        }
        emit Released(id);
    }

    /// @dev A statement falls: free whatever is still bound and take the stakes of the
    ///      backers. The author's loss is handled by `_strike`.
    function _fall(uint64 id, Statement storage s, Status status) private {
        s.status = status;
        s.openCase = 0;
        if (!s.released) _release(id, s);
        Backing[] storage list = _backings[id];
        for (uint256 i; i < list.length; ++i) {
            if (!list[i].takenBack) _loseStake(list[i].account, list[i].stake, status == Status.Conceded);
        }
    }

    function _openCase(uint64 id, Statement storage s, uint32 challenger, uint8 stake, bytes32 evidence)
        private
        returns (uint64 caseId)
    {
        caseId = ++caseCount;
        Case storage c = _cases[caseId];
        c.statement = id;
        c.challenger = challenger;
        c.stake = stake;
        c.evidence = evidence;
        c.fullJury = challenger != 0;
        c.openedAt = uint40(block.timestamp);
        s.status = Status.UnderReview;
        s.openCase = caseId;
        emit CaseOpened(caseId, id, challenger, stake, evidence);
    }

    function _open(uint64 caseId) private view returns (Case storage c) {
        c = _cases[caseId];
        if (c.openedAt == 0) revert UnknownCase();
        if (c.outcome != Outcome.Open) revert CaseIsClosed();
    }

    /// @dev Five people can clear a statement but not refute it: six votes out of five is
    ///      out of reach. Nobody who took the first look sits in the full jury.
    function _summon(uint64 caseId, Case storage c) private {
        uint8 size = c.fullJury ? JURY : FIRST_LOOK;
        c.panel = c.fullJury
            ? jury.summon(JURY, JURY_NEEDED, JURY_NEEDED, c.panel)
            : jury.summon(FIRST_LOOK, FIRST_LOOK + 1, FIRST_LOOK_NEEDED, 0);
        emit JurySummoned(caseId, c.panel, size);
    }

    /// @dev Conceding and stepping back are possible until the jurors are drawn.
    function _dismissJury(Case storage c) private {
        if (c.panel == 0) return;
        if (jury.isSeated(c.panel)) revert JuryAlreadySeated();
        jury.dismiss(c.panel);
    }

    function _close(uint64 caseId, Case storage c, Outcome outcome) private {
        uint64 id = c.statement;
        Statement storage s = _statements[id];
        c.outcome = outcome;

        if (outcome == Outcome.Refuted) {
            _fall(id, s, Status.Refuted);
            ++_accounts[s.author].refuted;
            _strike(s.author, s.stake, false);
        } else if (outcome == Outcome.Conceded) {
            _fall(id, s, Status.Conceded);
            ++_accounts[s.author].conceded;
            _strike(s.author, s.stake, true);
        } else {
            s.status = Status.Standing;
            s.openCase = 0;
            if (outcome == Outcome.Upheld && c.challenger == 0) {
                s.reviewed = true;
                ++_accounts[s.author].reviewed;
            }
        }

        if (c.challenger != 0) {
            _unbind(c.challenger, c.stake);
            if (outcome == Outcome.Upheld) _loseStake(c.challenger, c.stake, false);
            else if (outcome == Outcome.Dropped || outcome == Outcome.Undecided) _loseStake(c.challenger, c.stake, true);
        }
        emit CaseClosed(caseId, id, outcome);
    }
}

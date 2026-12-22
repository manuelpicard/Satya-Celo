// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {EIP712} from "@openzeppelin/contracts/utils/cryptography/EIP712.sol";
import {SignatureChecker} from "@openzeppelin/contracts/utils/cryptography/SignatureChecker.sol";
import {ISemaphore} from "@semaphore-protocol/contracts/interfaces/ISemaphore.sol";
import {ISemaphoreGroups} from "@semaphore-protocol/contracts/interfaces/ISemaphoreGroups.sol";
import {ISatyaIdentity} from "../interfaces/ISatyaIdentity.sol";
import {ISelfHub} from "./interfaces/ISelfHub.sol";
import {IPoseidonT3} from "./interfaces/IPoseidonT3.sol";
import {IJuryRecord} from "./interfaces/IJuryRecord.sol";

/// @title SatyaIdentity
/// @notice Privacy model of Satya V2. Prototype: not deployed, not audited.
///
///         One verified person can hold several public roles, and nobody can see on-chain
///         that the roles belong together, or which passport stands behind them:
///
///           Self proof, once per calendar year  ->  one place in the crowd of that year
///           Self proof, once in a lifetime      ->  one place in the crowd of first rights
///
///           place in the crowd of the year      ->  up to 2 names, and 1 juror seat per quarter
///           place in the crowd of first rights  ->  2 names that do not count as a restart
///           clean juror of a quarter            ->  1 service bonus, for any one name
///
///         Every arrow in the second block is a Semaphore proof: "I am one of this crowd, and I
///         have not used this right before." The contract never learns which member spoke.
///
///         What a name costs its owner: everything a name does stays with the name. A person who
///         drops a name can start over next year, but only two names per passport ever start
///         clean. Every later one is marked as a restart, so consumers can start it below zero.
///
///         What this does not hide: Self's yearly nullifier is public (it leads to no name and
///         to no other year), timing, and where the gas money comes from. All functions can
///         therefore be sent by anyone; the affected key only signs.
///
///         There is no owner, no upgrade path and no way to look behind a name.
contract SatyaIdentity is ISatyaIdentity, EIP712 {
    /// @dev The groups in which members hide.
    enum Crowd {
        Year,
        FirstRights,
        Jurors
    }

    struct Name {
        address key; // the only address that speaks for the name
        uint16 year; // last calendar year the name was confirmed for
        bool restart; // created without a first right
        uint32 keyChanges; // each key-change proof works once
        uint40 servesUntil; // last second of the service bonus, 0 without one
        uint256 place; // nullifier of the yearly place that controls the name
    }

    struct Seat {
        bytes32 id;
        address key;
        bool settled;
        uint256 serviceCommitment;
    }

    /// @notice Names one person can hold at the same time.
    uint256 public constant NAMES_PER_YEAR = 2;
    /// @notice Names per passport that ever start clean.
    uint256 public constant FIRST_RIGHTS = 2;
    /// @notice All proofs must use this tree depth (or the real depth, should a crowd outgrow it).
    ///         Semaphore's client publishes a shorter depth for the newest members of a crowd by
    ///         default. In a crowd of 17 that would identify the 17th.
    uint256 public constant TREE_DEPTH = 20;
    /// @notice How long a proof stays usable after someone else has joined the crowd.
    uint256 public constant ROOT_LIFETIME = 1 days;
    /// @notice Time after a quarter in which its last juries are drawn. No seat is settled before,
    ///         so nobody can collect the bonus first and then ignore a late call.
    uint256 public constant SETTLE_DELAY = 7 days;
    /// @notice Time after a quarter until service can be claimed. The crowd of clean jurors should
    ///         be complete by then.
    uint256 public constant CLAIM_DELAY = 30 days;
    /// @notice How long a service bonus outlives the following quarter, so the next one can overlap.
    uint256 public constant BONUS_GRACE = 60 days;
    /// @notice Period number of the lifetime admission. All other periods are calendar years.
    uint256 public constant ONCE = 0;

    bytes32 private constant PASSPORT = bytes32(uint256(1));
    uint256 private constant ADMISSION_DATA_LENGTH = 68; // 4 characters period, 64 characters hex
    uint256 private constant SNARK_SCALAR_FIELD =
        21888242871839275222246405745257275088548364400416034343698204186575808495617;

    bytes32 public constant ACCEPT_KEY_TYPEHASH = keccak256("AcceptKey(bytes32 role)");
    bytes32 public constant RENEW_NAME_TYPEHASH = keccak256("RenewName(bytes32 name,uint256 place)");

    ISelfHub public immutable selfHub;
    ISemaphore public immutable semaphore;
    IPoseidonT3 public immutable poseidon;
    /// @notice Jury contract. Its address is computed before deployment, so nobody can set it later.
    IJuryRecord public immutable jury;
    /// @notice Smallest crowd in which the contract accepts a proof. Nobody can be the first and only.
    uint256 public immutable minCrowd;
    /// @notice Self config that asks for nothing: no age, no country, no sanctions list.
    bytes32 public immutable selfConfigId;
    uint256 private immutable _addressHash;

    /// @notice Self nullifiers that were already admitted, per period.
    mapping(uint256 period => mapping(uint256 nullifier => bool)) public admitted;
    /// @notice Semaphore nullifiers that were already used, over all rights.
    mapping(uint256 nullifier => bool) public spent;
    /// @notice Addresses that already hold or held a role. One address, one role, once.
    mapping(address key => bool) public keyUsed;
    mapping(bytes32 name => Name) public names;

    mapping(address key => bytes32 name) private _nameOfKey;
    mapping(uint32 season => Seat[]) private _seats;
    mapping(Crowd => mapping(uint256 period => uint256)) private _groupPlusOne;

    event CrowdOpened(Crowd indexed crowd, uint256 indexed period, uint256 groupId);
    event NameCreated(bytes32 indexed name, address indexed key, uint256 year, bool restart);
    event NameRenewed(bytes32 indexed name, uint256 year);
    event KeyChanged(bytes32 indexed name, address indexed key);
    event SeatTaken(uint32 indexed season, bytes32 indexed seat, address indexed key, uint256 index);
    event SeatSettled(uint32 indexed season, bytes32 indexed seat);
    event ServiceClaimed(bytes32 indexed name, uint256 until);

    error BadProofFormat();
    error OnlySelfHub();
    error OnlyPassports();
    error TooMuchRevealed();
    error AlreadyAdmitted();
    error YearNotOpen();
    error CrowdNotOpen();
    error CrowdTooSmall(uint256 size, uint256 needed);
    error WrongTreeDepth();
    error WrongStatement();
    error InvalidProof();
    error AlreadySpent();
    error NoSuchRight();
    error KeyAlreadyUsed();
    error NoConsent();
    error UnknownName();
    error NotInControl();
    error WrongSeason();
    error BadCommitment();
    error AlreadySettled();
    error NotServedCleanly();
    error NotClaimable();

    constructor(ISelfHub selfHub_, IPoseidonT3 poseidon_, ISemaphore semaphore_, IJuryRecord jury_, uint256 minCrowd_)
        EIP712("SatyaIdentity", "1")
    {
        selfHub = selfHub_;
        poseidon = poseidon_;
        semaphore = semaphore_;
        jury = jury_;
        minCrowd = minCrowd_;

        ISelfHub.VerificationConfigV2 memory askForNothing;
        selfConfigId = selfHub_.setVerificationConfigV2(askForNothing);

        // Self hashes the endpoint as text: "0x" and 40 lowercase digits, cut after 31 characters.
        (uint256 head, uint256 tail) = _addressAsText(address(this));
        _addressHash = poseidon_.hash([head, tail]);
    }

    // ---------------------------------------------------------------------
    // Admission with Self
    // ---------------------------------------------------------------------

    /// @notice Entry point for Self's relayer. The user data is 68 ASCII characters: the period
    ///         ("2027", or "once" for the lifetime admission) and the Semaphore commitment in
    ///         lowercase hex. Self's proof covers it, so nobody can swap the commitment.
    /// @param proofPayload    | 32 attestationId | 65 signature | proof |
    /// @param userContextData | 32 destChainId | 32 userIdentifier | 68 user data |
    function verifySelfProof(bytes calldata proofPayload, bytes calldata userContextData) external {
        if (proofPayload.length < 98 || userContextData.length != 64 + ADMISSION_DATA_LENGTH) revert BadProofFormat();
        (uint256 period,) = _readAdmission(userContextData[64:]);
        selfHub.verify(
            abi.encodePacked(uint8(2), bytes31(0), selfScope(period), proofPayload),
            bytes.concat(selfConfigId, userContextData)
        );
    }

    /// @notice Called by Self's hub after it has checked the proof.
    function onVerificationSuccess(bytes memory output, bytes memory userData) external {
        if (msg.sender != address(selfHub)) revert OnlySelfHub();
        ISelfHub.GenericDiscloseOutputV2 memory result = abi.decode(output, (ISelfHub.GenericDiscloseOutputV2));
        if (result.attestationId != PASSPORT) revert OnlyPassports();
        // A client that asks for a name, a country or a wallet is broken. Fail before it does harm.
        if (result.userIdentifier != 0 || _revealsPerson(result)) revert TooMuchRevealed();

        (uint256 period, uint256 commitment) = _readAdmission(userData);
        if (period != ONCE) _requireOpenYear(period);
        if (admitted[period][result.nullifier]) revert AlreadyAdmitted();
        admitted[period][result.nullifier] = true;
        semaphore.addMember(_openCrowd(period == ONCE ? Crowd.FirstRights : Crowd.Year, period), commitment);
    }

    // ---------------------------------------------------------------------
    // Names
    // ---------------------------------------------------------------------

    /// @notice Creates a clean name with one of the two first rights of a passport.
    /// @param slot    Which of this year's two places to use, 0 or 1.
    /// @param right   Which of the two first rights to use, 0 or 1.
    /// @param key     Address that will speak for the name. Must not have had any role before.
    /// @param consent EIP-712 signature of `key` over AcceptKey(name). Empty if `key` is the caller.
    function createName(
        uint256 slot,
        uint256 right,
        address key,
        bytes calldata consent,
        ISemaphore.SemaphoreProof calldata place,
        ISemaphore.SemaphoreProof calldata first
    ) external returns (bytes32 name) {
        if (right >= FIRST_RIGHTS) revert NoSuchRight();
        // Both proofs name both nullifiers. Neither can be used without the other.
        uint256 message = _message(abi.encode("create name", key, place.nullifier, first.nullifier));
        _spend(first.nullifier);
        _check(Crowd.FirstRights, ONCE, scopeOf("first", ONCE, right), message, first);
        name = _createName(slot, key, consent, place, message, false);
    }

    /// @notice Creates a name without a first right. It is marked as a restart for good.
    function restartName(uint256 slot, address key, bytes calldata consent, ISemaphore.SemaphoreProof calldata place)
        external
        returns (bytes32 name)
    {
        uint256 message = _message(abi.encode("create name", key, place.nullifier, uint256(0)));
        name = _createName(slot, key, consent, place, message, true);
    }

    /// @notice Confirms a name for another year. From October on, a name that is valid now can be
    ///         confirmed for the coming year. A name that has lapsed can come back at any time.
    /// @param consent EIP-712 signature of the name's key over RenewName(name, place.nullifier).
    function renewName(
        bytes32 name,
        uint256 year,
        uint256 slot,
        bytes calldata consent,
        ISemaphore.SemaphoreProof calldata place
    ) external {
        Name storage n = _existing(name);
        _requireOpenYear(year);
        // An early renewal needs a place in both years. Otherwise one person could hold four names.
        uint256 thisYear = seasonNow() / 4;
        if (year == thisYear ? n.year >= year : n.year != thisYear) revert YearNotOpen();
        if (slot >= NAMES_PER_YEAR) revert NoSuchRight();

        _spend(place.nullifier);
        _check(Crowd.Year, year, scopeOf("name", year, slot), _message(abi.encode("renew name", name)), place);
        _requireConsent(n.key, keccak256(abi.encode(RENEW_NAME_TYPEHASH, name, place.nullifier)), consent);
        n.year = uint16(year);
        n.place = place.nullifier;
        emit NameRenewed(name, year);
    }

    /// @notice Replaces a lost or stolen key. Needs a proof from the place that controls the name.
    function changeKey(
        bytes32 name,
        uint256 slot,
        address newKey,
        bytes calldata consent,
        ISemaphore.SemaphoreProof calldata place
    ) external {
        Name storage n = _existing(name);
        if (n.place != place.nullifier) revert NotInControl();
        uint256 message = _message(abi.encode("change key", name, newKey, uint256(n.keyChanges)));
        _check(Crowd.Year, n.year, scopeOf("name", n.year, slot), message, place);
        _bindKey(newKey, name, consent);
        n.keyChanges++;
        n.key = newKey;
        _nameOfKey[newKey] = name;
        emit KeyChanged(name, newKey);
    }

    // ---------------------------------------------------------------------
    // Juror seats
    // ---------------------------------------------------------------------

    /// @notice Takes a juror seat for the next quarter. The list of a quarter is complete before
    ///         the quarter begins, so nobody can join to influence a draw.
    /// @param serviceCommitment Fresh Semaphore commitment, used later to claim the service bonus.
    function takeSeat(
        uint32 season,
        address key,
        bytes calldata consent,
        uint256 serviceCommitment,
        ISemaphore.SemaphoreProof calldata place
    ) external returns (bytes32 seat) {
        if (season != seasonNow() + 1) revert WrongSeason();
        if (serviceCommitment == 0 || serviceCommitment >= SNARK_SCALAR_FIELD) revert BadCommitment();
        _spend(place.nullifier);
        uint256 message = _message(abi.encode("take seat", key, serviceCommitment));
        _check(Crowd.Year, season / 4, scopeOf("seat", season, 0), message, place);

        seat = seatId(place.nullifier);
        _bindKey(key, seat, consent);
        emit SeatTaken(season, seat, key, _seats[season].length);
        _seats[season].push(Seat({id: seat, key: key, settled: false, serviceCommitment: serviceCommitment}));
    }

    /// @notice Puts a juror who did their duty into the crowd of clean jurors of that quarter.
    function settleSeat(uint32 season, uint256 index) external {
        if (block.timestamp < seasonStart(season + 1) + SETTLE_DELAY) revert WrongSeason();
        Seat storage seat = _seats[season][index];
        if (seat.settled) revert AlreadySettled();
        if (!jury.servedCleanly(seat.id)) revert NotServedCleanly();
        seat.settled = true;
        semaphore.addMember(_openCrowd(Crowd.Jurors, season), seat.serviceCommitment);
        emit SeatSettled(season, seat.id);
    }

    /// @notice Gives the service bonus of one clean seat to one name, without saying which seat.
    function claimService(bytes32 name, uint32 season, ISemaphore.SemaphoreProof calldata service) external {
        Name storage n = _existing(name);
        uint256 until = seasonStart(season + 2) + BONUS_GRACE - 1;
        if (block.timestamp < seasonStart(season + 1) + CLAIM_DELAY || block.timestamp > until) revert NotClaimable();
        _spend(service.nullifier);
        uint256 message = _message(abi.encode("claim service", name));
        _check(Crowd.Jurors, season, scopeOf("service", season, 0), message, service);
        if (until > n.servesUntil) n.servesUntil = uint40(until);
        emit ServiceClaimed(name, until);
    }

    // ---------------------------------------------------------------------
    // Read interface for the currency and the jury, see ISatyaIdentity
    // ---------------------------------------------------------------------

    /// @inheritdoc ISatyaIdentity
    /// @dev (0, 0) if the address never had a name or was replaced by a new key.
    function nameOf(address key) external view returns (bytes32 name, uint64 validUntil) {
        name = _nameOfKey[key];
        if (name == 0 || names[name].key != key) return (0, 0);
        validUntil = seasonStart((uint32(names[name].year) + 1) * 4) - 1;
    }

    /// @inheritdoc ISatyaIdentity
    /// @dev Restart means: created without one of the two first rights of a passport.
    function isRestart(bytes32 name) external view returns (bool) {
        return _existing(name).restart;
    }

    /// @inheritdoc ISatyaIdentity
    function servesUntil(bytes32 name) external view returns (uint64) {
        return names[name].servesUntil;
    }

    /// @inheritdoc ISatyaIdentity
    /// @dev Final once the quarter has begun.
    function seatCount(uint32 season) external view returns (uint32) {
        return uint32(_seats[season].length);
    }

    /// @inheritdoc ISatyaIdentity
    function seatAt(uint32 season, uint32 index) external view returns (bytes32 seat, address key) {
        Seat storage s = _seats[season][index];
        return (s.id, s.key);
    }

    // ---------------------------------------------------------------------
    // Read interface for clients that build proofs
    // ---------------------------------------------------------------------

    /// @notice Semaphore group of a crowd. Its members are in the events of the Semaphore contract.
    function groupOf(Crowd crowd, uint256 period) public view returns (uint256) {
        uint256 stored = _groupPlusOne[crowd][period];
        if (stored == 0) revert CrowdNotOpen();
        return stored - 1;
    }

    /// @notice Self scope of a period, the same value Self computes for this contract address and
    ///         the scope text "satya-2027" or "satya-once".
    function selfScope(uint256 period) public view returns (uint256) {
        return poseidon.hash([_addressHash, uint256(uint80(bytes10(abi.encodePacked("satya-", _periodText(period)))))]);
    }

    /// @notice Semaphore scope of a right: "name" (year, slot), "first" (0, right), "seat" (season, 0)
    ///         or "service" (season, 0). Bound to this chain and this contract.
    function scopeOf(string memory purpose, uint256 period, uint256 index) public view returns (uint256) {
        return uint256(keccak256(abi.encode(block.chainid, address(this), purpose, period, index)));
    }

    function nameId(uint256 place) public pure returns (bytes32) {
        return keccak256(abi.encode("satya name", place));
    }

    function seatId(uint256 place) public pure returns (bytes32) {
        return keccak256(abi.encode("satya seat", place));
    }

    // ---------------------------------------------------------------------
    // Calendar: a season is a quarter in UTC, numbered year * 4 + (0 to 3)
    // ---------------------------------------------------------------------

    /// @inheritdoc ISatyaIdentity
    function seasonNow() public view returns (uint32) {
        return seasonAt(block.timestamp);
    }

    /// @dev Days to calendar date after Howard Hinnant, "chrono-Compatible Low-Level Date Algorithms".
    function seasonAt(uint256 timestamp) public pure returns (uint32) {
        uint256 z = timestamp / 1 days + 719468;
        uint256 era = z / 146097;
        uint256 dayOfEra = z - era * 146097;
        uint256 yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36524 - dayOfEra / 146096) / 365;
        uint256 dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100); // from 1 March
        uint256 month = (5 * dayOfYear + 2) / 153; // March is 0
        // January and February belong to the next calendar year of this March-based count.
        return
            month >= 10
                ? uint32((yearOfEra + era * 400 + 1) * 4)
                : uint32((yearOfEra + era * 400) * 4 + (month + 2) / 3);
    }

    /// @notice First second of a season.
    function seasonStart(uint32 season) public pure returns (uint64) {
        uint256 quarter = season % 4;
        uint256 year = season / 4;
        // Day of the March-based year on which 1 January, 1 April, 1 July and 1 October fall.
        uint256 dayOfYear = [uint256(306), 31, 122, 214][quarter];
        if (quarter == 0) year -= 1;
        uint256 daysSinceEpoch = year * 365 + year / 4 - year / 100 + year / 400 + dayOfYear - 719468;
        return uint64(daysSinceEpoch * 1 days);
    }

    // ---------------------------------------------------------------------
    // Internal
    // ---------------------------------------------------------------------

    function _createName(
        uint256 slot,
        address key,
        bytes calldata consent,
        ISemaphore.SemaphoreProof calldata place,
        uint256 message,
        bool restart
    ) private returns (bytes32 name) {
        if (slot >= NAMES_PER_YEAR) revert NoSuchRight();
        uint256 year = seasonNow() / 4;
        _spend(place.nullifier);
        _check(Crowd.Year, year, scopeOf("name", year, slot), message, place);

        name = nameId(place.nullifier);
        _bindKey(key, name, consent);
        names[name] = Name({
            key: key, year: uint16(year), restart: restart, keyChanges: 0, servesUntil: 0, place: place.nullifier
        });
        _nameOfKey[key] = name;
        emit NameCreated(name, key, year, restart);
    }

    /// @dev Checks one Semaphore proof against exactly one crowd, one right and one statement.
    function _check(
        Crowd crowd,
        uint256 period,
        uint256 scope,
        uint256 message,
        ISemaphore.SemaphoreProof calldata proof
    ) private view {
        uint256 group = groupOf(crowd, period);
        ISemaphoreGroups tree = ISemaphoreGroups(address(semaphore));
        uint256 size = tree.getMerkleTreeSize(group);
        if (size < minCrowd) revert CrowdTooSmall(size, minCrowd);
        uint256 depth = tree.getMerkleTreeDepth(group);
        if (proof.merkleTreeDepth != (depth > TREE_DEPTH ? depth : TREE_DEPTH)) revert WrongTreeDepth();
        if (proof.scope != scope || proof.message != message) revert WrongStatement();
        if (!semaphore.verifyProof(group, proof)) revert InvalidProof();
    }

    function _spend(uint256 nullifier) private {
        if (spent[nullifier]) revert AlreadySpent();
        spent[nullifier] = true;
    }

    /// @dev One address, one role, once. This also stops people from linking their own roles.
    function _bindKey(address key, bytes32 role, bytes calldata consent) private {
        if (key == address(0) || keyUsed[key]) revert KeyAlreadyUsed();
        _requireConsent(key, keccak256(abi.encode(ACCEPT_KEY_TYPEHASH, role)), consent);
        keyUsed[key] = true;
    }

    function _requireConsent(address key, bytes32 structHash, bytes calldata consent) private view {
        if (msg.sender == key) return;
        if (!SignatureChecker.isValidSignatureNowCalldata(key, _hashTypedDataV4(structHash), consent)) {
            revert NoConsent();
        }
    }

    function _existing(bytes32 name) private view returns (Name storage n) {
        n = names[name];
        if (n.key == address(0)) revert UnknownName();
    }

    /// @dev Open are the current year and, from 1 October, the coming one.
    function _requireOpenYear(uint256 year) private view {
        uint32 season = seasonNow();
        if (year != season / 4 && !(season % 4 == 3 && year == season / 4 + 1)) revert YearNotOpen();
    }

    function _openCrowd(Crowd crowd, uint256 period) private returns (uint256 group) {
        if (_groupPlusOne[crowd][period] != 0) return _groupPlusOne[crowd][period] - 1;
        group = semaphore.createGroup(address(this), ROOT_LIFETIME);
        _groupPlusOne[crowd][period] = group + 1;
        emit CrowdOpened(crowd, period, group);
    }

    function _message(bytes memory statement) private pure returns (uint256) {
        return uint256(keccak256(statement));
    }

    /// @dev Undisclosed fields arrive as zero bytes, dates with "-" in between.
    function _revealsPerson(ISelfHub.GenericDiscloseOutputV2 memory result) private pure returns (bool) {
        for (uint256 i; i < result.name.length; i++) {
            if (!_isBlank(result.name[i])) return true;
        }
        return !_isBlank(result.issuingState) || !_isBlank(result.idNumber) || !_isBlank(result.nationality)
            || !_isBlank(result.dateOfBirth) || !_isBlank(result.gender) || !_isBlank(result.expiryDate)
            || result.ofac[0] || result.ofac[1] || result.ofac[2];
    }

    function _isBlank(string memory field) private pure returns (bool) {
        bytes memory raw = bytes(field);
        for (uint256 i; i < raw.length; i++) {
            if (raw[i] != 0 && raw[i] != "-") return false;
        }
        return true;
    }

    function _readAdmission(bytes memory data) private pure returns (uint256 period, uint256 commitment) {
        if (data.length != ADMISSION_DATA_LENGTH) revert BadProofFormat();
        if (bytes4(data) != "once") {
            for (uint256 i; i < 4; i++) {
                period = period * 10 + _digit(data[i], 10);
            }
            if (period == ONCE) revert BadProofFormat();
        }
        for (uint256 i = 4; i < ADMISSION_DATA_LENGTH; i++) {
            commitment = commitment << 4 | _digit(data[i], 16);
        }
    }

    function _digit(bytes1 character, uint256 base) private pure returns (uint256 value) {
        uint256 code = uint8(character);
        value = code >= 97 ? code - 87 : code >= 48 && code <= 57 ? code - 48 : base;
        if (value >= base) revert BadProofFormat();
    }

    function _periodText(uint256 period) private pure returns (bytes4) {
        if (period == ONCE) return "once";
        if (period > 9999) revert YearNotOpen();
        return bytes4(
            uint32(
                (period / 1000 + 48) << 24 | (period / 100 % 10 + 48) << 16 | (period / 10 % 10 + 48) << 8
                    | (period % 10 + 48)
            )
        );
    }

    function _addressAsText(address account) private pure returns (uint256 head, uint256 tail) {
        bytes memory text = abi.encodePacked("0x", new bytes(40));
        uint160 rest = uint160(account);
        for (uint256 i = 41; i > 1; i--) {
            uint8 digit = uint8(rest & 0xf);
            text[i] = bytes1(digit < 10 ? digit + 48 : digit + 87);
            rest >>= 4;
        }
        for (uint256 i; i < 42; i++) {
            if (i < 31) head = head << 8 | uint8(text[i]);
            else tail = tail << 8 | uint8(text[i]);
        }
    }
}

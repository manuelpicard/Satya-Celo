// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {PoseidonT3} from "poseidon-solidity/PoseidonT3.sol";
import {ISemaphore} from "@semaphore-protocol/contracts/interfaces/ISemaphore.sol";
import {SatyaIdentity} from "../../src/identity/SatyaIdentity.sol";
import {IJuryRecord} from "../../src/identity/interfaces/IJuryRecord.sol";
import {IPoseidonT3} from "../../src/identity/interfaces/IPoseidonT3.sol";
import {IdentityTestBase} from "./IdentityTestBase.sol";
import {AcceptingVerifier, MockJury} from "./IdentityMocks.sol";

/// @dev The rules around the proofs. The verifier accepts everything here, so each test plays a
///      person who holds a valid place.
contract SatyaIdentityTest is IdentityTestBase {
    address internal constant IDENTITY = 0x5a7A000000000000000000000000000000002027;
    uint256 internal constant CROWD = 5;
    uint256 internal constant ANNA = 0;
    uint256 internal constant BEN = 1;

    function setUp() public {
        _deploy(new AcceptingVerifier(), IDENTITY, CROWD);
        people = CROWD;
        _admitAll(2027);
        _admitAll(0);
    }

    // ------------------------------------------------------------------ admission

    /// @dev Expected values: hashEndpointWithScope(IDENTITY, "satya-2027") and so on, computed with
    ///      Self's own source (common/src/utils/scope.ts, commit fc48738b).
    function test_selfScopeMatchesSelfsOwnCode() public view {
        assertEq(
            identity.selfScope(2027), 19489349286972192672269109598153779999804292920481316718430970484440065269138
        );
        assertEq(
            identity.selfScope(2028), 15392773821477492708165787958080507302199728198422030116784292465270807500294
        );
        assertEq(identity.selfScope(0), 14676845925661174996116063303766547452108666609165998372927600480573612805728);
    }

    function test_onePersonIsAdmittedOncePerPeriod() public {
        bytes memory payload = _payload(1, ANNA, "");
        bytes memory again = _context(address(0), 2027, 1234);
        vm.expectRevert(SatyaIdentity.AlreadyAdmitted.selector);
        identity.verifySelfProof(payload, again);

        again = _context(address(0), 0, 1234);
        vm.expectRevert(SatyaIdentity.AlreadyAdmitted.selector);
        identity.verifySelfProof(payload, again);
    }

    function test_comingYearOpensInOctober() public {
        bytes memory payload = _payload(1, ANNA, "");
        bytes memory context = _context(address(0), 2028, 1234);
        vm.warp(identity.seasonStart(Q1_2027 + 3) - 1);
        vm.expectRevert(SatyaIdentity.YearNotOpen.selector);
        identity.verifySelfProof(payload, context);

        vm.warp(identity.seasonStart(Q1_2027 + 3));
        identity.verifySelfProof(payload, context);

        context = _context(address(0), 2029, 1234);
        vm.expectRevert(SatyaIdentity.YearNotOpen.selector);
        identity.verifySelfProof(payload, context);

        context = _context(address(0), 2026, 1234);
        vm.expectRevert(SatyaIdentity.YearNotOpen.selector);
        identity.verifySelfProof(payload, context);
    }

    function test_onlyPassportsAndNothingElseRevealed() public {
        bytes memory context = _context(address(0), 2027, 1234);
        bytes memory payload = _payload(2, 77, "");
        vm.expectRevert(SatyaIdentity.OnlyPassports.selector);
        identity.verifySelfProof(payload, context);

        payload = _payload(1, 77, "DEU");
        vm.expectRevert(SatyaIdentity.TooMuchRevealed.selector);
        identity.verifySelfProof(payload, context);

        payload = _payload(1, 77, "");
        context = _context(address(0xA11CE), 2027, 1234);
        vm.expectRevert(SatyaIdentity.TooMuchRevealed.selector);
        identity.verifySelfProof(payload, context);
    }

    function test_brokenAdmissionTextIsRejected() public {
        string memory zeros = "0000000000000000000000000000000000000000000000000000000000000000";
        string[5] memory broken = [
            string.concat("0000", zeros),
            string.concat("20a7", zeros),
            string.concat("2027", zeros, "0"),
            "2027",
            "2027ABCDEF0000000000000000000000000000000000000000000000000000000000"
        ];
        bytes memory payload = _payload(1, 77, "");
        for (uint256 i; i < broken.length; i++) {
            vm.expectRevert(SatyaIdentity.BadProofFormat.selector);
            identity.verifySelfProof(payload, abi.encodePacked(block.chainid, uint256(0), broken[i]));
        }
    }

    function test_onlyTheHubMayConfirmAnAdmission() public {
        vm.expectRevert(SatyaIdentity.OnlySelfHub.selector);
        identity.onVerificationSuccess("", "");
    }

    // ------------------------------------------------------------------ names

    function test_twoNamesPerYearAndNotMore() public {
        _create(ANNA, 0, 0, "a");
        _create(ANNA, 1, 1, "b");

        ISemaphore.SemaphoreProof memory place = _restartProof(ANNA, 0, "c");
        vm.expectRevert(SatyaIdentity.AlreadySpent.selector);
        identity.restartName(0, _key("c"), "", place);

        place = _restartProof(ANNA, 2, "c");
        vm.expectRevert(SatyaIdentity.NoSuchRight.selector);
        identity.restartName(2, _key("c"), "", place);
    }

    /// @dev The point of the lifetime admission: dropping a bad name at new year is not free.
    function test_onlyTwoCleanNamesInALifetime() public {
        _create(ANNA, 0, 0, "a");
        _create(ANNA, 1, 1, "b");
        vm.warp(YEAR_2028);
        _admitAll(2028);

        (ISemaphore.SemaphoreProof memory place, ISemaphore.SemaphoreProof memory first) =
            _createProofs(ANNA, 0, 0, "c");
        vm.expectRevert(SatyaIdentity.AlreadySpent.selector);
        identity.createName(0, 0, _key("c"), "", place, first);

        (place, first) = _createProofs(ANNA, 0, 2, "c");
        vm.expectRevert(SatyaIdentity.NoSuchRight.selector);
        identity.createName(0, 2, _key("c"), "", place, first);

        assertTrue(identity.isRestart(_restart(ANNA, 0, "c")));
    }

    function test_unusedFirstRightStaysValidForYears() public {
        _create(ANNA, 0, 0, "a");
        vm.warp(YEAR_2028);
        _admitAll(2028);
        assertFalse(identity.isRestart(_create(ANNA, 0, 1, "b")));
    }

    /// @dev Ben copies Anna's first right from the mempool and adds his own place.
    function test_firstRightCannotBeStolen() public {
        (, ISemaphore.SemaphoreProof memory annasRight) = _createProofs(ANNA, 0, 0, "a");
        ISemaphore.SemaphoreProof memory bensPlace = _proof(
            BEN, SatyaIdentity.Crowd.Year, 2027, "name", 0, abi.encode("create name", _key("a"), uint256(0), uint256(0))
        );
        bensPlace.message =
            uint256(keccak256(abi.encode("create name", _key("a"), bensPlace.nullifier, annasRight.nullifier)));
        vm.expectRevert(SatyaIdentity.WrongStatement.selector);
        identity.createName(0, 0, _key("a"), "", bensPlace, annasRight);
    }

    /// @dev Ben drops the first right from Anna's transaction to have her name marked as a restart.
    function test_firstRightCannotBeStripped() public {
        (ISemaphore.SemaphoreProof memory place,) = _createProofs(ANNA, 0, 0, "a");
        vm.expectRevert(SatyaIdentity.WrongStatement.selector);
        identity.restartName(0, _key("a"), "", place);
    }

    function test_keyMustAgreeAndIsUsedOnce() public {
        ISemaphore.SemaphoreProof memory place = _restartProof(ANNA, 0, "a");
        vm.expectRevert(SatyaIdentity.NoConsent.selector);
        identity.restartName(0, _key("a"), "", place);

        // The key itself may send the transaction instead of signing.
        vm.prank(_key("a"));
        identity.restartName(0, _key("a"), "", place);

        place = _restartProof(BEN, 0, "a");
        vm.prank(_key("a"));
        vm.expectRevert(SatyaIdentity.KeyAlreadyUsed.selector);
        identity.restartName(0, _key("a"), "", place);
    }

    function test_nobodySpeaksBeforeTheCrowdIsBigEnough() public {
        vm.warp(YEAR_2028);
        for (uint256 person; person < CROWD - 1; person++) {
            _admit(2028, person, _commitment(person, 2028));
        }
        ISemaphore.SemaphoreProof memory place = _restartProof(ANNA, 0, "a");
        vm.expectRevert(abi.encodeWithSelector(SatyaIdentity.CrowdTooSmall.selector, CROWD - 1, CROWD));
        identity.restartName(0, _key("a"), "", place);
    }

    function test_keyChangeWorksOnceAndOnlyFromThePlace() public {
        bytes32 name = _create(ANNA, 0, 0, "a");
        ISemaphore.SemaphoreProof memory change = _changeProof(ANNA, 2027, name, "a2", 0);
        identity.changeKey(name, 0, _key("a2"), _accept("a2", name), change);

        // The old proof cannot bring the lost key back, and nobody else can change the key.
        vm.expectRevert(SatyaIdentity.WrongStatement.selector);
        identity.changeKey(name, 0, _key("a2"), "", change);
        change = _changeProof(BEN, 2027, name, "b", 1);
        vm.expectRevert(SatyaIdentity.NotInControl.selector);
        identity.changeKey(name, 0, _key("b"), "", change);
        change = _changeProof(ANNA, 2027, name, "a", 1);
        vm.expectRevert(SatyaIdentity.KeyAlreadyUsed.selector);
        identity.changeKey(name, 0, _key("a"), "", change);
    }

    // ------------------------------------------------------------------ renewal

    function test_earlyRenewalNeedsANameThatIsValidNow() public {
        bytes32 name = _create(ANNA, 0, 0, "a");
        vm.warp(YEAR_2028); // the name lapses
        _admitAll(2028);
        vm.warp(identity.seasonStart(2028 * 4 + 3));
        _admitAll(2029);

        ISemaphore.SemaphoreProof memory place = _renewProof(ANNA, 2029, 0, name);
        vm.expectRevert(SatyaIdentity.YearNotOpen.selector);
        identity.renewName(name, 2029, 0, "", place);

        _renew(ANNA, 2028, 0, name, "a");
        _renew(ANNA, 2029, 0, name, "a");
        (, uint64 validUntil) = identity.nameOf(_key("a"));
        assertEq(validUntil, identity.seasonStart(2030 * 4) - 1);
    }

    function test_lapsedNameIsStillFoundAndCanComeBack() public {
        bytes32 name = _create(ANNA, 0, 0, "a");
        vm.warp(YEAR_2028 + 200 days);
        (bytes32 found, uint64 validUntil) = identity.nameOf(_key("a"));
        assertEq(found, name);
        assertEq(validUntil, YEAR_2028 - 1);

        _admitAll(2028);
        _renew(ANNA, 2028, 0, name, "a");
        (, validUntil) = identity.nameOf(_key("a"));
        assertEq(validUntil, YEAR_2029 - 1);
    }

    function test_renewalNeedsTheKeyAndMovesControl() public {
        bytes32 name = _create(ANNA, 0, 0, "a");
        vm.warp(YEAR_2028);
        _admitAll(2028);
        ISemaphore.SemaphoreProof memory place = _renewProof(BEN, 2028, 0, name);
        vm.expectRevert(SatyaIdentity.NoConsent.selector);
        identity.renewName(name, 2028, 0, "", place);

        _renew(ANNA, 2028, 1, name, "a");
        ISemaphore.SemaphoreProof memory old = _changeProof(ANNA, 2027, name, "a2", 0);
        vm.expectRevert(SatyaIdentity.NotInControl.selector);
        identity.changeKey(name, 0, _key("a2"), "", old);
    }

    function test_onePlaceRenewsOneName() public {
        bytes32 a = _create(ANNA, 0, 0, "a");
        bytes32 b = _create(ANNA, 1, 1, "b");
        vm.warp(YEAR_2028);
        _admitAll(2028);
        _renew(ANNA, 2028, 0, a, "a");

        ISemaphore.SemaphoreProof memory place = _renewProof(ANNA, 2028, 0, b);
        vm.expectRevert(SatyaIdentity.AlreadySpent.selector);
        identity.renewName(b, 2028, 0, "", place);
        place = _renewProof(ANNA, 2028, 2, b);
        vm.expectRevert(SatyaIdentity.NoSuchRight.selector);
        identity.renewName(b, 2028, 2, "", place);
    }

    // ------------------------------------------------------------------ seats and service

    function test_seatListIsCompleteBeforeTheQuarterBegins() public {
        _takeSeat(ANNA, Q2_2027, "seat a");
        ISemaphore.SemaphoreProof memory place = _seatProof(BEN, Q2_2027, "seat b");
        vm.warp(identity.seasonStart(Q2_2027));
        vm.expectRevert(SatyaIdentity.WrongSeason.selector);
        identity.takeSeat(Q2_2027, _key("seat b"), "", 1, place);

        assertEq(identity.seasonNow(), Q2_2027);
        assertEq(identity.seatCount(Q2_2027), 1);
        (, address key) = identity.seatAt(Q2_2027, 0);
        assertEq(key, _key("seat a"));
    }

    function test_oneSeatPerPersonAndQuarter() public {
        _takeSeat(ANNA, Q2_2027, "seat a");
        ISemaphore.SemaphoreProof memory place = _seatProof(ANNA, Q2_2027, "seat b");
        vm.expectRevert(SatyaIdentity.AlreadySpent.selector);
        identity.takeSeat(Q2_2027, _key("seat b"), "", _serviceCommitment("seat b"), place);

        vm.warp(identity.seasonStart(Q2_2027));
        _takeSeat(ANNA, Q2_2027 + 1, "seat b");
    }

    function test_nameKeyCannotHoldASeat() public {
        _create(ANNA, 0, 0, "a");
        ISemaphore.SemaphoreProof memory place = _seatProof(ANNA, Q2_2027, "a");
        vm.prank(_key("a"));
        vm.expectRevert(SatyaIdentity.KeyAlreadyUsed.selector);
        identity.takeSeat(Q2_2027, _key("a"), "", _serviceCommitment("a"), place);
    }

    function test_onlyCleanSeatsAreSettledAndOnlyOnce() public {
        bytes32 seat = _takeSeat(ANNA, Q2_2027, "seat a");
        jury.set(seat, true);
        vm.warp(identity.seasonStart(Q2_2027 + 1) + 7 days - 1);
        vm.expectRevert(SatyaIdentity.WrongSeason.selector);
        identity.settleSeat(Q2_2027, 0);

        vm.warp(identity.seasonStart(Q2_2027 + 1) + 7 days);
        jury.set(seat, false);
        vm.expectRevert(SatyaIdentity.NotServedCleanly.selector);
        identity.settleSeat(Q2_2027, 0);

        jury.set(seat, true);
        identity.settleSeat(Q2_2027, 0);
        vm.expectRevert(SatyaIdentity.AlreadySettled.selector);
        identity.settleSeat(Q2_2027, 0);
    }

    function test_serviceCountsOnceAndOnlyInItsWindow() public {
        bytes32 name = _create(ANNA, 0, 0, "a");
        _serveAll(Q2_2027);
        uint256 opens = identity.seasonStart(Q2_2027 + 1) + 30 days;
        uint256 closes = identity.seasonStart(Q2_2027 + 2) + 60 days - 1;
        ISemaphore.SemaphoreProof memory service = _serviceProof(ANNA, Q2_2027, name);

        vm.warp(opens - 1);
        vm.expectRevert(SatyaIdentity.NotClaimable.selector);
        identity.claimService(name, Q2_2027, service);

        vm.warp(opens);
        identity.claimService(name, Q2_2027, service);
        assertEq(identity.servesUntil(name), closes);
        vm.expectRevert(SatyaIdentity.AlreadySpent.selector);
        identity.claimService(name, Q2_2027, service);

        service = _serviceProof(BEN, Q2_2027, name);
        vm.warp(closes + 1);
        vm.expectRevert(SatyaIdentity.NotClaimable.selector);
        identity.claimService(name, Q2_2027, service);
    }

    // ------------------------------------------------------------------ calendar, deployment

    function test_knownDates() public view {
        assertEq(identity.seasonStart(2027 * 4), 1798761600);
        assertEq(identity.seasonStart(2027 * 4 + 1), 1806537600);
        assertEq(identity.seasonStart(2027 * 4 + 2), 1814400000);
        assertEq(identity.seasonStart(2027 * 4 + 3), 1822348800);
        assertEq(identity.seasonStart(2028 * 4), YEAR_2028);
        assertEq(identity.seasonAt(1835395200), 2028 * 4); // 29 February 2028
    }

    function testFuzz_everySecondBelongsToItsSeason(uint40 time) public view {
        uint32 season = identity.seasonAt(time);
        assertLe(identity.seasonStart(season), time);
        assertGt(identity.seasonStart(season + 1), time);
    }

    function test_juryAddressIsFixedWithoutAnAdmin() public {
        address expected = vm.computeCreateAddress(address(this), vm.getNonce(address(this)) + 1);
        SatyaIdentity fresh =
            new SatyaIdentity(hub, IPoseidonT3(address(PoseidonT3)), semaphore, IJuryRecord(expected), CROWD);
        assertEq(address(new MockJury()), expected);
        assertEq(address(fresh.jury()), expected);
    }

    // ------------------------------------------------------------------ the main promise

    /// @dev One person tries everything for about four years, at random times: clean names, restarts,
    ///      renewals of any name they ever had, also with rights that do not exist. They must never
    ///      hold more than two valid names, and never get more than two clean ones.
    /// forge-config: default.fuzz.runs = 128
    function testFuzz_neverMoreThanTwoValidNamesPerPerson(uint256 seed) public {
        bytes32[] memory created = new bytes32[](64);
        uint256 count;
        uint256 clean;
        for (uint256 step; step < 64; step++) {
            seed = uint256(keccak256(abi.encode(seed)));
            vm.warp(block.timestamp + (seed >> 16) % 45 days);
            uint256 year = identity.seasonNow() / 4;
            _admitAll(year);
            if (identity.seasonNow() % 4 == 3) _admitAll(year + 1);

            uint256 slot = (seed >> 64) % 4;
            uint256 right = (seed >> 80) % 3;
            string memory label = vm.toString(step);
            if (count == 0 || seed % 4 == 0) {
                (ISemaphore.SemaphoreProof memory place, ISemaphore.SemaphoreProof memory first) =
                    _createProofs(ANNA, slot, right, label);
                vm.prank(_key(label));
                try identity.createName(slot, right, _key(label), "", place, first) returns (bytes32 name) {
                    created[count++] = name;
                    clean++;
                } catch {}
            } else if (seed % 4 == 1) {
                ISemaphore.SemaphoreProof memory place = _restartProof(ANNA, slot, label);
                vm.prank(_key(label));
                try identity.restartName(slot, _key(label), "", place) returns (bytes32 name) {
                    created[count++] = name;
                } catch {}
            } else {
                bytes32 name = created[(seed >> 96) % count];
                uint256 target = year + (seed >> 112) % 2;
                ISemaphore.SemaphoreProof memory place = _renewProof(ANNA, target, slot, name);
                (address key,,,,,) = identity.names(name);
                vm.prank(key);
                try identity.renewName(name, target, slot, "", place) {} catch {}
            }

            uint256 valid;
            for (uint256 i; i < count; i++) {
                (address key,,,,,) = identity.names(created[i]);
                (, uint64 validUntil) = identity.nameOf(key);
                if (validUntil >= block.timestamp) valid++;
            }
            assertLe(valid, 2);
            assertLe(clean, 2);
        }
    }

    function _serveAll(uint32 season) private {
        for (uint256 person; person < CROWD; person++) {
            jury.set(_takeSeat(person, season, string.concat("seat ", vm.toString(person))), true);
        }
        vm.warp(identity.seasonStart(season + 1) + 7 days);
        for (uint256 i; i < CROWD; i++) {
            identity.settleSeat(season, i);
        }
    }
}

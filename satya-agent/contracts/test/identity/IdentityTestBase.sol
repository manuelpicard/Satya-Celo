// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {PoseidonT3} from "poseidon-solidity/PoseidonT3.sol";
import {Semaphore} from "@semaphore-protocol/contracts/Semaphore.sol";
import {ISemaphore} from "@semaphore-protocol/contracts/interfaces/ISemaphore.sol";
import {ISemaphoreVerifier} from "@semaphore-protocol/contracts/interfaces/ISemaphoreVerifier.sol";
import {SatyaIdentity} from "../../src/identity/SatyaIdentity.sol";
import {IPoseidonT3} from "../../src/identity/interfaces/IPoseidonT3.sol";
import {MockSelfHub, MockJury} from "./IdentityMocks.sol";

abstract contract IdentityTestBase is Test {
    uint256 internal constant JAN_15_2027 = 1799971200;
    uint256 internal constant YEAR_2028 = 1830297600; // 1 January 2028, 00:00 UTC
    uint256 internal constant YEAR_2029 = 1861920000;
    uint32 internal constant Q1_2027 = 2027 * 4;
    uint32 internal constant Q2_2027 = 2027 * 4 + 1;

    MockSelfHub internal hub;
    MockJury internal jury;
    Semaphore internal semaphore;
    SatyaIdentity internal identity;
    /// @dev How many people `_admitAll` admits.
    uint256 internal people;

    /// @dev Deploys at a fixed address, because every scope contains the contract address.
    function _deploy(ISemaphoreVerifier verifier, address at, uint256 minCrowd) internal {
        vm.warp(JAN_15_2027);
        hub = new MockSelfHub();
        jury = new MockJury();
        semaphore = new Semaphore(verifier);
        deployCodeTo(
            "SatyaIdentity.sol:SatyaIdentity",
            abi.encode(hub, IPoseidonT3(address(PoseidonT3)), semaphore, jury, minCrowd),
            at
        );
        identity = SatyaIdentity(at);
    }

    function _admit(uint256 period, uint256 person, uint256 commitment) internal {
        identity.verifySelfProof(_payload(1, person, ""), _context(address(0), period, commitment));
    }

    function _payload(uint256 attestationId, uint256 secret, string memory disclosed)
        internal
        pure
        returns (bytes memory)
    {
        return abi.encodePacked(attestationId, new bytes(65), abi.encode(secret, disclosed));
    }

    function _context(address wallet, uint256 period, uint256 commitment) internal view returns (bytes memory) {
        return abi.encodePacked(block.chainid, uint256(uint160(wallet)), _admissionText(period, commitment));
    }

    /// @dev What the web client puts into Self's `userDefinedData`.
    function _admissionText(uint256 period, uint256 commitment) internal pure returns (string memory) {
        string memory hexText = vm.replace(vm.toString(bytes32(commitment)), "0x", "");
        return string.concat(period == 0 ? "once" : vm.toString(period), hexText);
    }

    function _key(string memory label) internal pure returns (address) {
        return vm.addr(uint256(keccak256(bytes(label))));
    }

    function _accept(string memory label, bytes32 role) internal view returns (bytes memory) {
        return _sign(label, keccak256(abi.encode(identity.ACCEPT_KEY_TYPEHASH(), role)));
    }

    function _agreeToRenew(string memory label, bytes32 name, uint256 place) internal view returns (bytes memory) {
        return _sign(label, keccak256(abi.encode(identity.RENEW_NAME_TYPEHASH(), name, place)));
    }

    function _sign(string memory label, bytes32 structHash) private view returns (bytes memory) {
        (, string memory name, string memory version, uint256 chainId, address verifying,,) = identity.eip712Domain();
        bytes32 domain = keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
                keccak256(bytes(name)),
                keccak256(bytes(version)),
                chainId,
                verifying
            )
        );
        (uint8 v, bytes32 r, bytes32 s) =
            vm.sign(uint256(keccak256(bytes(label))), keccak256(abi.encodePacked(hex"1901", domain, structHash)));
        return abi.encodePacked(r, s, v);
    }

    // ------------------------------------------------------------------ people without real proofs
    //
    // For tests with a verifier that accepts everything. A person is a number, their place is
    // (person, year). As in Semaphore, the nullifier depends only on the person and the scope.

    function _commitment(uint256 person, uint256 period) internal pure returns (uint256) {
        return uint256(keccak256(abi.encode("commitment", person, period))) >> 8;
    }

    function _serviceCommitment(string memory label) internal pure returns (uint256) {
        return uint256(keccak256(abi.encode("service", label))) >> 8;
    }

    function _admitAll(uint256 year) internal {
        if (identity.admitted(year, hub.nullifierOf(0, identity.selfScope(year)))) return;
        for (uint256 person; person < people; person++) {
            _admit(year, person, _commitment(person, year));
        }
    }

    function _proof(
        uint256 person,
        SatyaIdentity.Crowd crowd,
        uint256 period,
        string memory purpose,
        uint256 index,
        bytes memory statement
    ) internal view returns (ISemaphore.SemaphoreProof memory proof) {
        proof.merkleTreeDepth = 20;
        try identity.groupOf(crowd, period) returns (uint256 group) {
            proof.merkleTreeRoot = semaphore.getMerkleTreeRoot(group);
        } catch {}
        proof.scope = identity.scopeOf(purpose, period, index);
        proof.nullifier = uint256(keccak256(abi.encode("nullifier", person, proof.scope))) >> 8;
        proof.message = uint256(keccak256(statement));
    }

    function _createProofs(uint256 person, uint256 slot, uint256 right, string memory label)
        internal
        view
        returns (ISemaphore.SemaphoreProof memory place, ISemaphore.SemaphoreProof memory first)
    {
        place = _proof(person, SatyaIdentity.Crowd.Year, identity.seasonNow() / 4, "name", slot, "");
        first = _proof(person, SatyaIdentity.Crowd.FirstRights, 0, "first", right, "");
        place.message = uint256(keccak256(abi.encode("create name", _key(label), place.nullifier, first.nullifier)));
        first.message = place.message;
    }

    function _restartProof(uint256 person, uint256 slot, string memory label)
        internal
        view
        returns (ISemaphore.SemaphoreProof memory place)
    {
        place = _proof(person, SatyaIdentity.Crowd.Year, identity.seasonNow() / 4, "name", slot, "");
        place.message = uint256(keccak256(abi.encode("create name", _key(label), place.nullifier, uint256(0))));
    }

    function _changeProof(uint256 person, uint256 year, bytes32 name, string memory label, uint256 changes)
        internal
        view
        returns (ISemaphore.SemaphoreProof memory)
    {
        bytes memory statement = abi.encode("change key", name, _key(label), changes);
        return _proof(person, SatyaIdentity.Crowd.Year, year, "name", 0, statement);
    }

    function _renewProof(uint256 person, uint256 year, uint256 slot, bytes32 name)
        internal
        view
        returns (ISemaphore.SemaphoreProof memory)
    {
        return _proof(person, SatyaIdentity.Crowd.Year, year, "name", slot, abi.encode("renew name", name));
    }

    function _seatProof(uint256 person, uint32 season, string memory label)
        internal
        view
        returns (ISemaphore.SemaphoreProof memory place)
    {
        place = _proof(person, SatyaIdentity.Crowd.Year, season / 4, "seat", 0, "");
        place.scope = identity.scopeOf("seat", season, 0);
        place.nullifier = uint256(keccak256(abi.encode("nullifier", person, place.scope))) >> 8;
        place.message = uint256(keccak256(abi.encode("take seat", _key(label), _serviceCommitment(label))));
    }

    function _serviceProof(uint256 person, uint32 season, bytes32 name)
        internal
        view
        returns (ISemaphore.SemaphoreProof memory)
    {
        return _proof(person, SatyaIdentity.Crowd.Jurors, season, "service", 0, abi.encode("claim service", name));
    }

    function _create(uint256 person, uint256 slot, uint256 right, string memory label) internal returns (bytes32) {
        (ISemaphore.SemaphoreProof memory place, ISemaphore.SemaphoreProof memory first) =
            _createProofs(person, slot, right, label);
        bytes memory consent = _accept(label, identity.nameId(place.nullifier));
        return identity.createName(slot, right, _key(label), consent, place, first);
    }

    function _restart(uint256 person, uint256 slot, string memory label) internal returns (bytes32) {
        ISemaphore.SemaphoreProof memory place = _restartProof(person, slot, label);
        bytes memory consent = _accept(label, identity.nameId(place.nullifier));
        return identity.restartName(slot, _key(label), consent, place);
    }

    function _renew(uint256 person, uint256 year, uint256 slot, bytes32 name, string memory label) internal {
        ISemaphore.SemaphoreProof memory place = _renewProof(person, year, slot, name);
        identity.renewName(name, year, slot, _agreeToRenew(label, name, place.nullifier), place);
    }

    function _takeSeat(uint256 person, uint32 season, string memory label) internal returns (bytes32) {
        ISemaphore.SemaphoreProof memory place = _seatProof(person, season, label);
        bytes memory consent = _accept(label, identity.seatId(place.nullifier));
        return identity.takeSeat(season, _key(label), consent, _serviceCommitment(label), place);
    }
}

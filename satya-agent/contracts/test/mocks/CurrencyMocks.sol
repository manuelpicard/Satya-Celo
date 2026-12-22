// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ISatyaIdentity} from "../../src/interfaces/ISatyaIdentity.sol";
import {IRandomBeacon} from "../../src/interfaces/IRandomBeacon.sol";

/// @dev Stand-in for an identity adapter. A name is reported for one wallet at a time. Every
///      season has the same number of seats, each with a new pseudonym and the same key.
contract MockIdentity is ISatyaIdentity {
    uint256 public constant SEASON = 91 days;
    uint160 internal constant FIRST_KEY = 0x5EA70000;

    struct Proof {
        bytes32 name;
        uint64 validUntil;
    }

    mapping(address wallet => Proof) private _names;
    mapping(bytes32 name => address wallet) public walletOf;
    mapping(bytes32 name => bool) public isRestart;
    mapping(bytes32 name => uint64) public servesUntil;
    uint32 private _seats;

    function proveName(address wallet, bytes32 name, uint64 validUntil) external {
        delete _names[walletOf[name]];
        _names[wallet] = Proof(name, validUntil);
        walletOf[name] = wallet;
    }

    function setRestart(bytes32 name) external {
        isRestart[name] = true;
    }

    function proveService(bytes32 name, uint64 until) external {
        servesUntil[name] = until;
    }

    function setSeats(uint32 count) external {
        _seats = count;
    }

    function nameOf(address wallet) external view returns (bytes32, uint64) {
        return (_names[wallet].name, _names[wallet].validUntil);
    }

    function seasonNow() external view returns (uint32) {
        return uint32(block.timestamp / SEASON);
    }

    function seatCount(uint32) external view returns (uint32) {
        return _seats;
    }

    function seatAt(uint32 season, uint32 index) external pure returns (bytes32 seat, address key) {
        return (keccak256(abi.encode("seat", season, index)), address(FIRST_KEY + index));
    }
}

/// @dev A beacon with a new round every 30 seconds. A value exists once its round is due.
contract MockBeacon is IRandomBeacon {
    uint256 public constant PERIOD = 30;
    bytes32 public salt = "satya";
    bool public silent;
    mapping(uint64 round => bytes32 value) public forced;

    function setSalt(bytes32 newSalt) external {
        salt = newSalt;
    }

    function setSilent(bool isSilent) external {
        silent = isSilent;
    }

    function force(uint64 round, bytes32 value) external {
        forced[round] = value;
    }

    function roundAt(uint256 timestamp) public pure returns (uint64) {
        return uint64(timestamp / PERIOD + 1);
    }

    function randomness(uint64 round) external view returns (bytes32) {
        if (silent || uint256(round) * PERIOD > block.timestamp) return 0;
        if (forced[round] != 0) return forced[round];
        return keccak256(abi.encode(salt, round));
    }
}

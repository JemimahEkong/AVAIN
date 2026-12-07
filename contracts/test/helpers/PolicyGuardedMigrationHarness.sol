// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {TapeoutPolicyGate} from "../../src/TapeoutPolicyGate.sol";

/// @title PolicyGuardedMigrationHarness
/// @notice TEST HARNESS ONLY — not a production contract.
///
/// It exists to prove one property during the Stage 2 rehearsal: a migration
/// can only change state when the real TapeOut circuit returned allow. It
/// derives the six policy bits from its own storage (so a caller cannot spoof
/// them), asks the gate, and only mutates afterwards.
///
/// The production MigrationManager (Stage 3) keeps the same call order and adds
/// request ids, statuses, expiry and re-evaluation at execution.
contract PolicyGuardedMigrationHarness {
    struct PairPolicy {
        bool permitted;
        bool downgradeAllowed;
    }

    TapeoutPolicyGate public immutable gate;

    mapping(bytes32 => bool) public registered;
    mapping(bytes32 => uint8) public levelOf;
    mapping(bytes32 => mapping(bytes32 => PairPolicy)) public pairPolicy;
    mapping(address => bytes32) public schemeOf;
    mapping(address => bool) public busy;

    uint256 public updates;

    error PolicyDenied(bytes1 inputs);
    error SameScheme();
    error SourceNotDeclared();

    constructor(TapeoutPolicyGate gate_) {
        gate = gate_;
    }

    // ---------------------------------------------------------------- setup

    function registerScheme(bytes32 id, uint8 level) external {
        registered[id] = true;
        levelOf[id] = level;
    }

    function setPairPolicy(bytes32 from, bytes32 to, bool permitted, bool downgradeAllowed) external {
        pairPolicy[from][to] = PairPolicy({permitted: permitted, downgradeAllowed: downgradeAllowed});
    }

    function seedAccount(address account, bytes32 schemeId) external {
        schemeOf[account] = schemeId;
    }

    function setBusy(address account, bool value) external {
        busy[account] = value;
    }

    // ---------------------------------------------------------------- policy

    /// @notice The six bits, derived from harness state, LSB first.
    function inputsFor(address account, bytes32 to) public view returns (bytes1) {
        bytes32 from = schemeOf[account];
        if (from == to) revert SameScheme();
        if (from == bytes32(0)) revert SourceNotDeclared();

        PairPolicy memory p = pairPolicy[from][to];
        uint8 bits;

        if (registered[to]) bits |= 1; // toRegistered
        if (p.permitted) bits |= 2; // permitted
        if (registered[to] && registered[from] && levelOf[to] < levelOf[from]) bits |= 4; // isDowngrade
        if (p.downgradeAllowed) bits |= 8; // downgradeAllowed
        if (registered[from]) bits |= 16; // fromRegistered
        if (!busy[account]) bits |= 32; // stateValid

        return bytes1(bits);
    }

    /// @notice Preview: does the circuit allow this migration right now?
    function preview(address account, bytes32 to) external view returns (bool allow, bytes1 inputs) {
        inputs = inputsFor(account, to);
        allow = gate.evaluate(inputs);
    }

    /// @notice Ask TapeOut, then (only on allow) update state.
    function migrate(address account, bytes32 to) external returns (bytes1 inputs) {
        inputs = inputsFor(account, to);
        if (!gate.evaluate(inputs)) revert PolicyDenied(inputs);

        schemeOf[account] = to;
        updates += 1;
    }
}

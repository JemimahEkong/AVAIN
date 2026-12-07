// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title PolicySpec
/// @notice The exact artifact that is taped out by TapeOut and enforced by
///         `TapeoutPolicyGate`. Kept in one place so the offline simulator
///         (`tools/policy-circuit.mjs`), the deploy script and the tests all
///         refer to the same 70 bytes.
///
///         allow = toRegistered AND permitted AND fromRegistered
///                 AND stateValid AND (NOT isDowngrade OR downgradeAllowed)
///
///         nIn = 6, nOut = 1, nState = 0 (combinational, so `eval` is legal).
///         Compiled by hand to 10 NAND gates — NAND is TapeOut's only
///         combinational primitive.
///
///         The netlist is data, not a mock: these are the bytes that were
///         accepted by the real processor in the Stage 2 rehearsal and whose
///         digest the gate pins.
library PolicySpec {
    /// @dev 10 NAND records x 7 bytes = 70 bytes, hex produced by
    ///      `node tools/policy-circuit.mjs`.
    bytes internal constant NETLIST =
        hex"0000000200000300000008000008000000060000070000000a00000a0000000900000b0000000c00000c000000050000050000000400000e0000000d00000f00000010000010";

    uint32 internal constant N_IN = 6;
    uint32 internal constant N_OUT = 1;
    uint32 internal constant GATE_COUNT = 10;

    /// @notice keccak256 of `NETLIST`; the value `TapeoutPolicyGate` requires.
    function digest() internal pure returns (bytes32) {
        return keccak256(NETLIST);
    }
}

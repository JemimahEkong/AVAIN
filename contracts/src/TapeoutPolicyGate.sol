// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {ITapeoutCircuits} from "./tapeout/ITapeout.sol";

/// @title TapeoutPolicyGate
/// @notice The single point where AVAIN talks to TapeOut.
///
/// Encodes the six migration-policy bits as one byte and calls the real
/// processor's `eval(circuitId, inputs)` view function, which runs the taped-out
/// NAND netlist on chain. Returns true only when the circuit's output bit is 1.
///
/// Fail-closed by construction:
///  - any revert inside TapeOut (unknown circuit, no code, upgraded processor,
///    bad decode) propagates and aborts the caller's transaction;
///  - an empty or malformed output is a revert, never a silent `false`/`true`.
///
/// The constructor binds the gate to one circuit and **pins** the expected
/// digest of its netlist: deployment reverts unless the netlist on chain hashes
/// to exactly the digest AVAIN built and rehearsed. Anyone can re-derive it from
/// `PolicySpec.NETLIST` or from `processor.netlist(circuitId)`.
contract TapeoutPolicyGate {
    /// @notice TapeOut processor (the circuits ERC-721 contract).
    address public immutable processor;
    /// @notice Circuit id on that processor.
    uint256 public immutable circuitId;
    /// @notice keccak256 of the netlist this gate enforces.
    bytes32 public immutable netlistDigest;

    /// @notice Policy circuit shape: 6 inputs, 1 output, combinational.
    uint32 public constant POLICY_N_IN = 6;
    uint32 public constant POLICY_N_OUT = 1;

    error ProcessorHasNoCode(address processor);
    error WrongCircuitShape(uint32 nIn, uint32 nOut, uint32 nState);
    error NetlistDigestMismatch(bytes32 expected, bytes32 actual);
    error EmptyDecision();

    /// @param expectedNetlistDigest keccak256 of the 70-byte policy netlist.
    constructor(address processor_, uint256 circuitId_, bytes32 expectedNetlistDigest) {
        if (processor_.code.length == 0) revert ProcessorHasNoCode(processor_);

        (uint32 nIn, uint32 nOut, uint32 nState,) = ITapeoutCircuits(processor_).circuitInfo(circuitId_);

        if (nIn != POLICY_N_IN || nOut != POLICY_N_OUT || nState != 0) {
            revert WrongCircuitShape(nIn, nOut, nState);
        }

        bytes32 actual = keccak256(ITapeoutCircuits(processor_).netlist(circuitId_));
        if (actual != expectedNetlistDigest) revert NetlistDigestMismatch(expectedNetlistDigest, actual);

        processor = processor_;
        circuitId = circuitId_;
        netlistDigest = actual;
    }

    /// @notice Ask the taped-out circuit whether this migration is allowed.
    /// @param inputs Packed policy bits, LSB first:
    ///        bit0 toRegistered, bit1 permitted, bit2 isDowngrade,
    ///        bit3 downgradeAllowed, bit4 fromRegistered, bit5 stateValid.
    function evaluate(bytes1 inputs) public view returns (bool) {
        bytes memory raw = ITapeoutCircuits(processor).eval(circuitId, abi.encodePacked(inputs));
        if (raw.length == 0) revert EmptyDecision();
        return (uint8(raw[0]) & 0x01) == 0x01;
    }

    /// @notice Same decision plus the raw output byte, for the UI's policy trace.
    function evaluateVerbose(bytes1 inputs) external view returns (bool allow, bytes memory raw) {
        raw = ITapeoutCircuits(processor).eval(circuitId, abi.encodePacked(inputs));
        if (raw.length == 0) revert EmptyDecision();
        allow = (uint8(raw[0]) & 0x01) == 0x01;
    }

    /// @notice True when the processor still returns exactly the pinned netlist.
    /// @dev Lets the UI show "circuit unchanged" instead of assuming it.
    function netlistIntact() external view returns (bool) {
        return keccak256(ITapeoutCircuits(processor).netlist(circuitId)) == netlistDigest;
    }
}

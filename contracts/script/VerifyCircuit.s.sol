// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "forge-std/Script.sol";

import {PolicySpec} from "../src/PolicySpec.sol";

interface ITapeoutCircuitsView {
    function circuitInfo(uint256 id) external view returns (uint32 nIn, uint32 nOut, uint32 nState, uint32 gateCount);
    function netlist(uint256 id) external view returns (bytes memory);
    function eval(uint256 id, bytes calldata inputs) external view returns (bytes memory);
    function nextId() external view returns (uint256);
}

/// @notice Step 7 of the AVAIN mainnet deployment: read-only verification that
///         the freshly taped-out circuit is exactly the AVAIN policy circuit.
///
///         It stops the deployment before the gate is created if anything is
///         off: wrong shape, wrong netlist length, wrong digest, or any of the
///         64 input combinations disagreeing with the policy formula
///         allow = toRegistered AND permitted AND fromRegistered
///                 AND stateValid AND (NOT isDowngrade OR downgradeAllowed).
///
///         Never broadcasts.
///         Env: AVAIN_PROCESSOR, AVAIN_CIRCUIT_ID
contract VerifyCircuit is Script {
    bytes32 internal constant EXPECTED_DIGEST =
        0x455a8e4be471a5b9a57745277b8c63241c89b7b40af35d91aeb155cb9e8d18fc;

    uint256 internal passes;
    uint256 internal fails;

    function run() external {
        address processor = vm.envAddress("AVAIN_PROCESSOR");
        uint256 circuitId = vm.envUint("AVAIN_CIRCUIT_ID");

        console.log("");
        console.log("AVAIN policy circuit verification (read-only)");
        console.log("-------------------------------------------");
        console.log("processor:", processor);
        console.log("circuit id:", circuitId);

        _check("chain id is 196", block.chainid == 196, vm.toString(block.chainid));
        _check("processor has code", processor.code.length > 0, "ok");

        ITapeoutCircuitsView cpu = ITapeoutCircuitsView(processor);
        (uint32 nIn, uint32 nOut, uint32 nState, uint32 gates) = cpu.circuitInfo(circuitId);
        _check("shape is 6 inputs", nIn == 6, vm.toString(uint256(nIn)));
        _check("shape is 1 output", nOut == 1, vm.toString(uint256(nOut)));
        _check("shape is 0 state inputs (combinational)", nState == 0, vm.toString(uint256(nState)));
        _check("gate count is 10", gates == 10, vm.toString(uint256(gates)));

        bytes memory live = cpu.netlist(circuitId);
        _check("netlist is 70 bytes", live.length == 70, vm.toString(live.length));
        _check(
            "live netlist equals PolicySpec.NETLIST",
            keccak256(live) == keccak256(PolicySpec.NETLIST),
            vm.toString(keccak256(live))
        );
        _check("digest matches the expected policy digest", keccak256(live) == EXPECTED_DIGEST, vm.toString(keccak256(live)));

        // Full 64-row truth table against the live circuit.
        uint256 mismatches;
        for (uint256 bits = 0; bits < 64; bits++) {
            bool expected = _expectedPolicy(bits);
            bool actual = _eval(cpu, circuitId, uint8(bits));
            if (actual != expected) mismatches++;
        }
        _check("all 64 input combinations match the policy formula", mismatches == 0, vm.toString(mismatches));

        console.log("-------------------------------------------");
        console.log("checks passed:", passes);
        console.log("checks failed:", fails);
        if (fails == 0) {
            console.log("CIRCUIT: PASS");
        } else {
            console.log("CIRCUIT: FAIL - do not deploy the gate");
            revert("circuit verification failed");
        }
    }

    function _eval(ITapeoutCircuitsView cpu, uint256 id, uint8 bits) internal view returns (bool) {
        bytes memory raw = cpu.eval(id, abi.encodePacked(bytes1(bits)));
        if (raw.length == 0) return false;
        return (uint8(raw[0]) & 0x01) == 0x01;
    }

    /// @dev bit0 toRegistered, bit1 permitted, bit2 isDowngrade,
    ///      bit3 downgradeAllowed, bit4 fromRegistered, bit5 stateValid.
    function _expectedPolicy(uint256 bits) internal pure returns (bool) {
        bool toRegistered = (bits & 0x01) != 0;
        bool permitted = (bits & 0x02) != 0;
        bool isDowngrade = (bits & 0x04) != 0;
        bool downgradeAllowed = (bits & 0x08) != 0;
        bool fromRegistered = (bits & 0x10) != 0;
        bool stateValid = (bits & 0x20) != 0;
        return toRegistered && permitted && fromRegistered && stateValid && (!isDowngrade || downgradeAllowed);
    }

    function _check(string memory label, bool passed, string memory detail) internal {
        if (passed) {
            passes++;
            console.log(string.concat("[PASS] ", label, " :: ", detail));
        } else {
            fails++;
            console.log(string.concat("[FAIL] ", label, " :: ", detail));
        }
    }
}

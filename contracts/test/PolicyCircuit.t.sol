// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";
import {console} from "forge-std/console.sol";

import {PolicySpec} from "../src/PolicySpec.sol";
import {LocalNandProcessor} from "./helpers/LocalNandProcessor.sol";

/// @notice Re-verifies, in Solidity, the artifact that actually goes on chain:
///         the 70 netlist bytes are decoded and evaluated for all 64 inputs and
///         compared against the intended predicate. This is not a re-test of a
///         stand-in — the same bytes are hashed into `TapeoutPolicyGate`'s
///         pinned digest and taped out on the fork.
contract PolicyCircuitTest is Test {
    uint256 internal constant SIGNALS = 18; // 2 constants + 6 inputs + 10 gates

    function test_policySpec_shape() public pure {
        assertEq(PolicySpec.NETLIST.length, 70, "10 NAND records x 7 bytes");
        assertEq(PolicySpec.NETLIST.length / 7, PolicySpec.GATE_COUNT, "gate count");
        assertEq(PolicySpec.N_IN, 6, "nIn");
        assertEq(PolicySpec.N_OUT, 1, "nOut");
    }

    function test_policySpec_onlyNandRecords() public pure {
        for (uint256 e = 0; e < PolicySpec.GATE_COUNT; e++) {
            assertEq(uint8(PolicySpec.NETLIST[e * 7]), 0x00, "TAP-20 NAND record");
        }
    }

    function test_policySpec_signalIndicesValid() public pure {
        for (uint256 e = 0; e < PolicySpec.GATE_COUNT; e++) {
            uint256 a = _u24(e * 7 + 1);
            uint256 b = _u24(e * 7 + 4);
            // A gate may only read constants, inputs, or earlier gates.
            assertLt(a, 2 + PolicySpec.N_IN + e, "a refers to a produced signal");
            assertLt(b, 2 + PolicySpec.N_IN + e, "b refers to a produced signal");
        }
    }

    function test_policySpec_digestIsStable() public pure {
        // Changing the bytes changes the digest the gate pins at deployment.
        assertEq(PolicySpec.digest(), keccak256(PolicySpec.NETLIST), "digest covers the netlist");
        assertTrue(PolicySpec.digest() != bytes32(0), "digest is not zero");
    }

    /// @notice The exhaustive table: 64 input combinations, 3 of which allow.
    function test_netlist_allSixtyFourRows() public pure {
        uint256 allowed;
        for (uint16 v = 0; v < 64; v++) {
            bool expected = expectedFor(uint8(v));
            assertEq(simulate(uint8(v)), expected ? 1 : 0, "netlist matches the predicate");
            if (expected) allowed++;
        }
        assertEq(allowed, 3, "3 of 64 rows allow");
    }

    function test_netlist_allowedRowsAreExpected() public pure {
        assertEq(simulate(0x33), 1, "no downgrade, all required bits");
        assertEq(simulate(0x3B), 1, "downgrade allowed is irrelevant when not a downgrade");
        assertEq(simulate(0x3F), 1, "authorised downgrade");

        assertEq(simulate(0x37), 0, "unauthorised downgrade denied");
        assertEq(simulate(0x32), 0, "missing stateValid");
        assertEq(simulate(0x31), 0, "missing permitted");
        assertEq(simulate(0x23), 0, "missing fromRegistered");
        assertEq(simulate(0x13), 0, "missing toRegistered");
    }

    /// @notice The gate and the local NAND VM must agree on every row.
    function test_gate_agreesWithLocalVmOnAllRows() public {
        LocalNandProcessor local = new LocalNandProcessor(
            PolicySpec.NETLIST, PolicySpec.N_IN, PolicySpec.N_OUT
        );

        for (uint16 v = 0; v < 64; v++) {
            bytes memory raw = local.eval(1, abi.encodePacked(bytes1(uint8(v))));
            assertEq(raw.length, 1, "one output byte");
            assertEq(uint8(raw[0]) & 1, simulate(uint8(v)), "local VM agrees with the processor double");
        }
    }

    // ------------------------------------------------------------- internals

    /// @dev Independent statement of intent, written from the prose, not the code.
    function expectedFor(uint8 v) internal pure returns (bool) {
        bool toRegistered = (v & 1) != 0;
        bool permitted = (v & 2) != 0;
        bool isDowngrade = (v & 4) != 0;
        bool downgradeAllowed = (v & 8) != 0;
        bool fromRegistered = (v & 16) != 0;
        bool stateValid = (v & 32) != 0;

        return toRegistered && permitted && fromRegistered && stateValid
            && (!isDowngrade || downgradeAllowed);
    }

    /// @dev TAP-20 §2/§4 NAND evaluation over `PolicySpec.NETLIST`.
    function simulate(uint8 v) internal pure returns (uint8) {
        uint8[SIGNALS] memory s;
        s[0] = 0;
        s[1] = 1;
        for (uint256 i = 0; i < 6; i++) {
            s[2 + i] = (v >> i) & 1;
        }

        uint256 produced = 8;
        for (uint256 e = 0; e < PolicySpec.GATE_COUNT; e++) {
            uint256 a = _u24(e * 7 + 1);
            uint256 b = _u24(e * 7 + 4);
            s[produced] = (s[a] == 1 && s[b] == 1) ? 0 : 1;
            produced++;
        }
        return s[produced - 1];
    }

    function _u24(uint256 p) internal pure returns (uint256) {
        return (uint256(uint8(PolicySpec.NETLIST[p])) << 16)
            | (uint256(uint8(PolicySpec.NETLIST[p + 1])) << 8)
            | uint256(uint8(PolicySpec.NETLIST[p + 2]));
    }
}

// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";
import {console} from "forge-std/console.sol";
import {ITapeoutFactory, ITapeoutCircuits, ITapeoutTransistors} from "../src/tapeout/ITapeout.sol";
import {TapeoutPolicyGate} from "../src/TapeoutPolicyGate.sol";
import {PolicyGuardedMigrationHarness} from "./helpers/PolicyGuardedMigrationHarness.sol";

/// @notice Stage 2 rehearsal: AVAIN's policy circuit, evaluated by the real
///         TapeOut processor on a fork of X Layer mainnet.
///
/// Chain setup (createCPU, BEM approvals, mint, tapeout) is done against the
/// fork by `script/rehearse-fork.sh`, because real transactions must go through
/// the node's gas accounting rather than the test VM's. This test then verifies
/// the resulting circuit and the Solidity integration:
///
///   X_LAYER_RPC=http://127.0.0.1:8545 \
///   AVAIN_CIRCUITS=0x... AVAIN_TRANSISTORS=0x... AVAIN_CIRCUIT_ID=1 \
///   forge test --match-contract ForkRehearsal -vv
///
/// Nothing is mocked: every `eval` below is a STATICCALL into the deployed
/// TapeOut processor implementation.
contract ForkRehearsalTest is Test {
    address internal constant FACTORY = 0x1f09DAeFA827f02CBb40967cc91b259763760761;

    // output of tools/policy-circuit.mjs: 10 NAND, 70 bytes, 6 in / 1 out
    bytes internal constant NETLIST =
        hex"0000000200000300000008000008000000060000070000000a00000a0000000900000b0000000c00000c000000050000050000000400000e0000000d00000f00000010000010";

    uint32 internal constant N_IN = 6;
    uint32 internal constant N_OUT = 1;
    uint256 internal constant EXPECTED_GATES = 10;

    ITapeoutCircuits internal cpu;
    ITapeoutTransistors internal transistors;
    uint256 internal circuitId;
    bool internal ready;

    function setUp() public {
        string memory rpc = vm.envOr("X_LAYER_RPC", string(""));
        address circuitsAddr = vm.envOr("AVAIN_CIRCUITS", address(0));
        circuitId = vm.envOr("AVAIN_CIRCUIT_ID", uint256(0));

        if (bytes(rpc).length == 0 || circuitsAddr == address(0) || circuitId == 0) {
            ready = false;
            return;
        }

        vm.createSelectFork(rpc);
        ready = true;
        cpu = ITapeoutCircuits(circuitsAddr);
        transistors = ITapeoutTransistors(vm.envAddress("AVAIN_TRANSISTORS"));
    }

    function test_stage2_forkRehearsal() public {
        vm.skip(!ready);

        assertEq(block.chainid, 196, "must be an X Layer mainnet fork");
        require(NETLIST.length == 70, "netlist must be 70 bytes");

        // ---- 1. the processor is registered with the real factory --------
        assertTrue(ITapeoutFactory(FACTORY).isCPU(address(cpu)), "processor registered");
        assertEq(cpu.transistors(), address(transistors), "processor -> transistors");
        assertEq(transistors.circuits(), address(cpu), "transistors -> processor");

        console.log("== AVAIN TapeOut rehearsal ==");
        console.log("processor  ", address(cpu));
        console.log("transistors", address(transistors));
        console.log("circuitId  ", circuitId);

        // ---- 2. the circuit on chain is exactly our netlist --------------
        (uint32 nIn, uint32 nOut, uint32 nState, uint32 gateCount) = cpu.circuitInfo(circuitId);
        assertEq(nIn, N_IN, "nIn");
        assertEq(nOut, N_OUT, "nOut");
        assertEq(nState, 0, "combinational");
        assertEq(gateCount, EXPECTED_GATES, "gateCount");
        assertEq(cpu.netlist(circuitId), NETLIST, "netlist stored byte for byte");
        assertEq(cpu.nextId(), circuitId, "nextId is the last id");

        // ---- 3. bind the gate to the live circuit ------------------------
        uint256 g = gasleft();
        TapeoutPolicyGate gate = new TapeoutPolicyGate(address(cpu), circuitId, keccak256(NETLIST));
        uint256 gateDeployGas = g - gasleft();
        assertEq(gate.processor(), address(cpu), "gate processor");
        assertEq(gate.circuitId(), circuitId, "gate circuit");
        assertEq(gate.netlistDigest(), keccak256(NETLIST), "gate pins the netlist");

        console.log("\n-- circuit --");
        console.log("  nIn / nOut", nIn, nOut);
        console.log("  nState / gates", nState, gateCount);

        // ---- 4. all 64 input combinations -------------------------------
        uint256 allowedRows;
        for (uint16 v = 0; v < 64; v++) {
            uint8 packed = uint8(v);
            bool expected = _reference(packed);

            // (a) local NAND VM over the same bytes
            assertEq(_simulateNetlist(packed), expected ? 1 : 0, "local NAND VM");

            // (b) the gate -> TapeOut
            assertEq(gate.evaluate(bytes1(packed)), expected, "gate decision");

            // (c) TapeOut directly
            bytes memory raw = cpu.eval(circuitId, abi.encodePacked(bytes1(packed)));
            assertEq(raw.length, 1, "one output byte");
            assertEq(uint8(raw[0]) & 0x01, expected ? 1 : 0, "eval decision");

            if (expected) allowedRows++;
        }
        assertEq(allowedRows, 3, "3 of 64 rows allow");

        g = gasleft();
        cpu.eval(circuitId, abi.encodePacked(bytes1(0x3F)));
        uint256 evalGas = g - gasleft();

        console.log("\n-- evaluation --");
        console.log("  rows verified 64/64, allowing:", allowedRows);
        console.log("  eval gas (10 gates)", evalGas);

        // ---- 5. a denied migration cannot change state ------------------
        PolicyGuardedMigrationHarness harness = new PolicyGuardedMigrationHarness(gate);

        bytes32 ECDSA = keccak256("ECDSA_SECP256K1");
        bytes32 MLDSA = keccak256("ML_DSA_65");
        harness.registerScheme(ECDSA, 20);
        harness.registerScheme(MLDSA, 80);
        harness.setPairPolicy(ECDSA, MLDSA, true, false);
        harness.setPairPolicy(MLDSA, ECDSA, true, false);

        address alice = address(0xB0B);
        harness.seedAccount(alice, ECDSA);

        (bool previewAllow, bytes1 previewBits) = harness.preview(alice, MLDSA);
        assertTrue(previewAllow, "ECDSA -> ML-DSA allowed");
        assertEq(uint8(previewBits), 0x33, "bits toReg|permitted|fromReg|stateValid");

        harness.migrate(alice, MLDSA);
        assertEq(harness.updates(), 1, "allowed migration applied");
        assertEq(harness.schemeOf(alice), MLDSA, "scheme advanced");

        // unregistered target
        bytes32 UNKNOWN = keccak256("NOT_REGISTERED");
        harness.setPairPolicy(MLDSA, UNKNOWN, true, true);
        vm.expectRevert();
        harness.migrate(alice, UNKNOWN);
        assertEq(harness.updates(), 1, "denied: no state update");
        assertEq(harness.schemeOf(alice), MLDSA, "denied: unchanged");

        // unauthorised downgrade
        vm.expectRevert();
        harness.migrate(alice, ECDSA);
        assertEq(harness.updates(), 1, "downgrade denied: no state update");
        assertEq(harness.schemeOf(alice), MLDSA, "downgrade denied: unchanged");

        // authorised downgrade
        harness.setPairPolicy(MLDSA, ECDSA, true, true);
        harness.migrate(alice, ECDSA);
        assertEq(harness.schemeOf(alice), ECDSA, "authorised downgrade applied");
        assertEq(harness.updates(), 2, "counted");

        // invalid migration state
        harness.setBusy(alice, true);
        vm.expectRevert();
        harness.migrate(alice, MLDSA);
        assertEq(harness.updates(), 2, "busy: no state update");
        harness.setBusy(alice, false);

        // invalid request: same scheme
        vm.expectRevert(PolicyGuardedMigrationHarness.SameScheme.selector);
        harness.migrate(alice, ECDSA);

        // invalid request: no source declared
        vm.expectRevert(PolicyGuardedMigrationHarness.SourceNotDeclared.selector);
        harness.migrate(address(0xDEAD), MLDSA);

        console.log("\n-- guarded migrations --");
        console.log("  allowed applied; every denial left state untouched");

        // ---- 6. failure scenarios ---------------------------------------
        // unknown circuit id: constructor reads circuitInfo
        vm.expectRevert();
        new TapeoutPolicyGate(address(cpu), 999_999, keccak256(NETLIST));

        // processor with no code
        vm.expectRevert(
            abi.encodeWithSelector(TapeoutPolicyGate.ProcessorHasNoCode.selector, address(0x1234))
        );
        new TapeoutPolicyGate(address(0x1234), 1, keccak256(NETLIST));

        // missing input byte cannot reach evaluate (bytes1 is fixed by the ABI)
        (bool okNoArg,) = address(gate).call(abi.encodeWithSelector(TapeoutPolicyGate.evaluate.selector));
        assertFalse(okNoArg, "missing input byte rejected");

        // TapeOut reads short inputs leniently: empty == all-zero == deny
        assertEq(uint8(cpu.eval(circuitId, "")[0]) & 1, 0, "empty input denies");
        assertFalse(gate.evaluate(bytes1(0x00)), "all-zero bits deny");

        // extra bytes are ignored by the processor
        assertEq(cpu.eval(circuitId, hex"3f00"), cpu.eval(circuitId, hex"3f"), "extra bytes ignored");

        // unavailable processor: remove the code under the gate
        uint256 snap = vm.snapshotState();
        vm.etch(address(cpu), "");
        vm.expectRevert();
        gate.evaluate(bytes1(0x3F));
        vm.revertToState(snap);
        assertTrue(gate.evaluate(bytes1(0x3F)), "gate recovers");

        console.log("\n-- failure scenarios --");
        console.log("  bad circuit id, no-code processor, missing/empty input,");
        console.log("  extra bytes, unavailable processor: all rejected");
        console.log("\n-- gas --");
        console.log("  gate deploy", gateDeployGas);
        console.log("  eval (10 gates)", evalGas);
    }

    // ------------------------------------------------------------- helpers

    /// @dev Reference predicate, independent of the netlist.
    function _reference(uint8 v) internal pure returns (bool) {
        bool toRegistered = (v & 1) != 0;
        bool permitted = (v & 2) != 0;
        bool isDowngrade = (v & 4) != 0;
        bool downgradeAllowed = (v & 8) != 0;
        bool fromRegistered = (v & 16) != 0;
        bool stateValid = (v & 32) != 0;
        return toRegistered && permitted && fromRegistered && stateValid
            && (!isDowngrade || downgradeAllowed);
    }

    /// @dev Decode the 70 bytes and run one NAND-only beat (TAP-20 §2/§4).
    function _simulateNetlist(uint8 v) internal pure returns (uint8) {
        uint256 gates = NETLIST.length / 7;
        uint8[18] memory s;
        s[0] = 0;
        s[1] = 1;
        for (uint256 i = 0; i < 6; i++) {
            s[2 + i] = uint8((v >> i) & 1);
        }
        uint256 produced = 8;
        for (uint256 e = 0; e < gates; e++) {
            require(uint8(NETLIST[e * 7]) == 0x00, "only NAND supported");
            uint256 a = _u24(e * 7 + 1);
            uint256 b = _u24(e * 7 + 4);
            s[produced] = (s[a] == 1 && s[b] == 1) ? 0 : 1;
            produced++;
        }
        return s[produced - 1];
    }

    function _u24(uint256 p) internal pure returns (uint256) {
        return (uint256(uint8(NETLIST[p])) << 16) | (uint256(uint8(NETLIST[p + 1])) << 8)
            | uint256(uint8(NETLIST[p + 2]));
    }
}

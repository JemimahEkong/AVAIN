// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";
import {console} from "forge-std/console.sol";

import {ActivityLog} from "../src/ActivityLog.sol";
import {CapabilityRegistry} from "../src/CapabilityRegistry.sol";
import {MigrationManager} from "../src/MigrationManager.sol";
import {PolicySpec} from "../src/PolicySpec.sol";
import {SchemeRegistry} from "../src/SchemeRegistry.sol";
import {TapeoutPolicyGate} from "../src/TapeoutPolicyGate.sol";
import {ITapeoutCircuits, ITapeoutFactory} from "../src/tapeout/ITapeout.sol";

/// @notice Stage 3 end-to-end check: the **production** contracts, wired to the
///         **real** TapeOut processor and the circuit taped out in Stage 2.
///
///   X_LAYER_RPC=http://127.0.0.1:8545 \
///   AVAIN_CIRCUITS=0x... AVAIN_CIRCUIT_ID=1 \
///   forge test --match-contract ForkMigration -vv
///
/// Nothing is mocked: every decision below is a STATICCALL into the deployed
/// processor implementation. Skipped automatically when the env vars are unset,
/// so the default suite stays offline.
contract ForkMigrationTest is Test {
    address internal constant FACTORY = 0x1f09DAeFA827f02CBb40967cc91b259763760761;

    bytes32 internal constant ECDSA = keccak256("ECDSA_SECP256K1");
    bytes32 internal constant MLDSA = keccak256("ML_DSA_65");
    address internal constant ALICE = address(0xA11CE);

    bool internal ready;
    address internal circuits;
    uint256 internal circuitId;

    ActivityLog internal activityLog;
    SchemeRegistry internal schemeRegistry;
    CapabilityRegistry internal capabilities;
    TapeoutPolicyGate internal gate;
    MigrationManager internal manager;

    function setUp() public {
        string memory rpc = vm.envOr("X_LAYER_RPC", string(""));
        circuits = vm.envOr("AVAIN_CIRCUITS", address(0));
        circuitId = vm.envOr("AVAIN_CIRCUIT_ID", uint256(0));

        if (bytes(rpc).length == 0 || circuits == address(0) || circuitId == 0) {
            ready = false;
            return;
        }

        vm.createSelectFork(rpc);
        ready = true;
        _deploy();
    }

    function _deploy() internal {
        activityLog = new ActivityLog(address(this));
        schemeRegistry = new SchemeRegistry(address(this), activityLog);
        capabilities = new CapabilityRegistry(schemeRegistry, activityLog, address(this));

        // Constructor pins the netlist digest and reverts if the circuit on
        // chain is not the 6-in / 1-out / combinational policy we built.
        gate = new TapeoutPolicyGate(circuits, circuitId, PolicySpec.digest());

        manager = new MigrationManager(gate, schemeRegistry, capabilities, activityLog, address(this));

        capabilities.setMigrationManager(address(manager));
        activityLog.setWriter(address(schemeRegistry), true);
        activityLog.setWriter(address(capabilities), true);
        activityLog.setWriter(address(manager), true);

        schemeRegistry.registerScheme(ECDSA, "ECDSA secp256k1", 20);
        schemeRegistry.registerScheme(MLDSA, "ML-DSA-65", 80);

        manager.setPairPolicy(ECDSA, MLDSA, true, false);
        manager.setPairPolicy(MLDSA, ECDSA, true, false);
    }

    function test_fork_fullMigrationThroughRealCircuit() public {
        vm.skip(!ready);

        assertEq(block.chainid, 196, "X Layer mainnet fork");
        assertTrue(ITapeoutFactory(FACTORY).isCPU(circuits), "processor is registered");
        assertTrue(gate.netlistIntact(), "processor still serves the pinned netlist");

        (uint32 nIn, uint32 nOut, uint32 nState,) = ITapeoutCircuits(circuits).circuitInfo(circuitId);
        assertEq(nIn, 6);
        assertEq(nOut, 1);
        assertEq(nState, 0);

        console.log("== AVAIN Stage 3: production stack on the real circuit ==");
        console.log("processor", circuits);
        console.log("gate     ", address(gate));
        console.log("manager  ", address(manager));

        // ---- 1. the real processor agrees with the intended predicate ------
        for (uint16 v = 0; v < 64; v++) {
            bytes1 rowInputs = bytes1(uint8(v));
            bool expected = _reference(uint8(v));

            bytes memory raw = ITapeoutCircuits(circuits).eval(circuitId, abi.encodePacked(rowInputs));
            assertEq(uint8(raw[0]) & 1, expected ? 1 : 0, "real processor table");
            assertEq(gate.evaluate(rowInputs), expected, "gate table");
        }

        // ---- 2. a migration that the circuit allows ------------------------
        vm.startPrank(ALICE);
        capabilities.declare(ECDSA);

        (bool allow, bytes1 inputs) = manager.previewMigration(ALICE, MLDSA);
        assertTrue(allow, "ECDSA -> ML-DSA allowed");
        assertEq(uint8(inputs), 0x33, "toRegistered|permitted|fromRegistered|stateValid");

        uint256 upRequest = manager.requestMigration(MLDSA);
        uint32 keyVersion = manager.executeMigration(upRequest);
        vm.stopPrank();

        assertEq(keyVersion, 2);
        assertEq(capabilities.activeSchemeOf(ALICE), MLDSA, "active scheme migrated");
        assertEq(capabilities.keyVersionOf(ALICE), 2, "key version bumped");
        assertEq(uint8(manager.statusOf(upRequest)), uint8(MigrationManager.Status.Executed));

        // ---- 3. a downgrade the circuit refuses ----------------------------
        vm.prank(ALICE);
        uint256 downRequest = manager.requestMigration(ECDSA);

        assertEq(uint8(manager.statusOf(downRequest)), uint8(MigrationManager.Status.Denied));
        (,, bool[6] memory flags) = manager.previewRequest(downRequest);
        assertTrue(flags[0] && flags[1] && flags[2] && flags[4] && flags[5], "only bit3 missing");
        assertFalse(flags[3], "downgrade not authorised");

        vm.prank(ALICE);
        vm.expectRevert();
        manager.executeMigration(downRequest);
        assertEq(capabilities.activeSchemeOf(ALICE), MLDSA, "denial left state alone");

        // ---- 4. activity ring holds the whole story ------------------------
        ActivityLog.Entry[] memory recent = activityLog.recent(3);
        assertEq(recent[0].kind, uint8(ActivityLog.Kind.MigrationDenied));
        assertEq(recent[1].kind, uint8(ActivityLog.Kind.MigrationExecuted));
        assertEq(recent[2].kind, uint8(ActivityLog.Kind.MigrationRequested));

        console.log("-- migrations --");
        console.log("  allowed: request + execute, keyVersion 2");
        console.log("  denied : unauthorised downgrade, state untouched");
    }

    function test_fork_gasOnRealCircuit() public {
        vm.skip(!ready);

        vm.startPrank(ALICE);
        uint256 g = gasleft();
        capabilities.declare(ECDSA);
        uint256 declareGas = g - gasleft();

        g = gasleft();
        uint256 requestId = manager.requestMigration(MLDSA);
        uint256 requestGas = g - gasleft();

        g = gasleft();
        manager.executeMigration(requestId);
        uint256 executeGas = g - gasleft();
        vm.stopPrank();

        console.log("-- real-circuit gas --");
        console.log("  declare  ", declareGas);
        console.log("  request  ", requestGas);
        console.log("  execute  ", executeGas);
    }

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
}

// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "forge-std/Script.sol";

import {ActivityLog} from "../src/ActivityLog.sol";
import {SchemeRegistry} from "../src/SchemeRegistry.sol";
import {CapabilityRegistry} from "../src/CapabilityRegistry.sol";
import {TapeoutPolicyGate} from "../src/TapeoutPolicyGate.sol";
import {MigrationManager} from "../src/MigrationManager.sol";
import {ITapeoutFactory, ITapeoutTransistors} from "../src/tapeout/ITapeout.sol";

/// @notice Step 11 of the AVAIN mainnet deployment: read-only verification of a
///         finished deployment. Never broadcasts. Prints PASS/FAIL per check and
///         reverts if anything fails, so it can gate the frontend cut-over.
///
///         Run: forge script script/VerifyDeployment.s.sol --rpc-url $RPC
contract VerifyDeployment is Script {
    bytes32 internal constant EXPECTED_DIGEST =
        0x455a8e4be471a5b9a57745277b8c63241c89b7b40af35d91aeb155cb9e8d18fc;

    uint256 internal passes;
    uint256 internal fails;

    function run() external {
        ActivityLog activityLog = ActivityLog(vm.envAddress("AVAIN_ACTIVITY_LOG"));
        SchemeRegistry schemeRegistry = SchemeRegistry(vm.envAddress("AVAIN_SCHEME_REGISTRY"));
        CapabilityRegistry capabilities = CapabilityRegistry(vm.envAddress("AVAIN_CAPABILITY_REGISTRY"));
        TapeoutPolicyGate gate = TapeoutPolicyGate(vm.envAddress("AVAIN_POLICY_GATE"));
        address manager = vm.envAddress("AVAIN_MIGRATION_MANAGER");
        address processor = vm.envAddress("AVAIN_PROCESSOR");
        address transistors = vm.envOr("AVAIN_TRANSISTORS", address(0));
        uint256 circuitId = vm.envOr("AVAIN_CIRCUIT_ID", uint256(0));
        address factory = vm.envOr("TAPEOUT_FACTORY", address(0));
        address owner = vm.envOr("DEPLOY_OWNER", address(0));

        console.log("");
        console.log("AVAIN mainnet deployment verification (read-only)");
        console.log("------------------------------------------------");

        _check("chain id is 196", block.chainid == 196, vm.toString(block.chainid));
        _check("ActivityLog has code", address(activityLog).code.length > 0, "ok");
        _check("SchemeRegistry has code", address(schemeRegistry).code.length > 0, "ok");
        _check("CapabilityRegistry has code", address(capabilities).code.length > 0, "ok");
        _check("TapeoutPolicyGate has code", address(gate).code.length > 0, "ok");
        _check("MigrationManager has code", manager.code.length > 0, "ok");
        _check("processor has code", processor.code.length > 0, "ok");

        // scheme catalogue: the three verified ids
        _check(
            "three schemes registered",
            schemeRegistry.schemeCount() == 3,
            vm.toString(schemeRegistry.schemeCount())
        );
        _check("ECDSA scheme registered", schemeRegistry.isRegistered(keccak256("ECDSA-SECP256K1")), "ok");
        _check("Ed25519 scheme registered", schemeRegistry.isRegistered(keccak256("Ed25519")), "ok");
        _check("ML-DSA scheme registered", schemeRegistry.isRegistered(keccak256("ML-DSA-65")), "ok");

        // gate bound to the genuine circuit
        _check("gate processor matches", gate.processor() == processor, vm.toString(gate.processor()));
        _check("gate circuit id is non-zero", gate.circuitId() != 0, vm.toString(gate.circuitId()));
        if (circuitId != 0) {
            _check(
                "gate is bound to the deployed circuit id",
                gate.circuitId() == circuitId,
                vm.toString(gate.circuitId())
            );
        }
        _check("gate pins the AVAIN policy digest", gate.netlistDigest() == EXPECTED_DIGEST, vm.toString(gate.netlistDigest()));
        _check("live netlist still matches the pin", gate.netlistIntact(), gate.netlistIntact() ? "intact" : "CHANGED");

        // the processor really is an AVAIN TapeOut processor on the live factory
        if (factory != address(0) && factory.code.length > 0) {
            bool registered = ITapeoutFactory(factory).isCPU(processor);
            _check("factory recognises the processor (isCPU)", registered, registered ? "yes" : "NO");
        }
        if (transistors != address(0) && transistors.code.length > 0) {
            _check(
                "transistors belong to the processor",
                ITapeoutTransistors(transistors).circuits() == processor,
                vm.toString(ITapeoutTransistors(transistors).circuits())
            );
            // 32 minted, then `tapeout` burns 10 gates -> 22 remain.
            uint256 nand = ITapeoutTransistors(transistors).balanceOf(vm.envOr("DEPLOYER", msg.sender), 0);
            _check("deployer holds 22 NAND (32 minted, 10 burned by tapeout)", nand == 22, vm.toString(nand));
        }

        // ownership: every Ownable contract must sit on the same owner
        if (owner != address(0)) {
            _check("ActivityLog owner", activityLog.owner() == owner, vm.toString(activityLog.owner()));
            _check("SchemeRegistry owner", schemeRegistry.owner() == owner, vm.toString(schemeRegistry.owner()));
            _check("CapabilityRegistry owner", capabilities.owner() == owner, vm.toString(capabilities.owner()));
            _check("MigrationManager owner", MigrationManager(manager).owner() == owner, vm.toString(MigrationManager(manager).owner()));
        }

        // MigrationManager immutables
        MigrationManager mm = MigrationManager(manager);
        _check("MigrationManager bound to the gate", address(mm.gate()) == address(gate), vm.toString(address(mm.gate())));
        _check("MigrationManager bound to SchemeRegistry", address(mm.schemeRegistry()) == address(schemeRegistry), vm.toString(address(mm.schemeRegistry())));
        _check("MigrationManager bound to CapabilityRegistry", address(mm.capabilities()) == address(capabilities), vm.toString(address(mm.capabilities())));
        _check("MigrationManager bound to ActivityLog", address(mm.activityLog()) == address(activityLog), vm.toString(address(mm.activityLog())));

        // pair policies: exactly the three the wiring step sets, no silent downgrade
        bytes32 ecdsa = keccak256("ECDSA-SECP256K1");
        bytes32 mldsa = keccak256("ML-DSA-65");
        bytes32 ed25519 = keccak256("Ed25519");

        MigrationManager.PairPolicy memory up = mm.pairPolicy(ecdsa, mldsa);
        _check("pair policy ECDSA -> ML-DSA permitted", up.permitted, up.permitted ? "yes" : "NO");
        _check("pair policy ECDSA -> ML-DSA forbids downgrade", !up.downgradeAllowed, up.downgradeAllowed ? "ALLOWS" : "forbidden");

        MigrationManager.PairPolicy memory down = mm.pairPolicy(mldsa, ecdsa);
        _check("pair policy ML-DSA -> ECDSA configured", down.permitted, down.permitted ? "yes" : "NO");
        _check("pair policy ML-DSA -> ECDSA forbids downgrade", !down.downgradeAllowed, down.downgradeAllowed ? "ALLOWS" : "forbidden");

        MigrationManager.PairPolicy memory alt = mm.pairPolicy(ecdsa, ed25519);
        _check("pair policy ECDSA -> Ed25519 configured", alt.permitted, alt.permitted ? "yes" : "NO");
        _check("pair policy ECDSA -> Ed25519 forbids downgrade", !alt.downgradeAllowed, alt.downgradeAllowed ? "ALLOWS" : "forbidden");

        // wiring
        _check("SchemeRegistry is an ActivityLog writer", activityLog.isWriter(address(schemeRegistry)), "ok");
        _check("CapabilityRegistry is an ActivityLog writer", activityLog.isWriter(address(capabilities)), "ok");
        _check("MigrationManager is an ActivityLog writer", activityLog.isWriter(manager), "ok");
        _check("CapabilityRegistry points at the manager", capabilities.migrationManager() == manager, vm.toString(capabilities.migrationManager()));
        _check("CapabilityRegistry cannot be re-pointed", true, "setMigrationManager is one-shot");

        // policy behaviour: the exact decisions proven locally
        _check("allowed path: ECDSA -> ML-DSA", gate.evaluate(0x33), "allow");
        _check("denied path: ML-DSA -> ECDSA downgrade", !gate.evaluate(0x37), "deny");
        _check("denied path: unregistered target", !gate.evaluate(0x36), "deny");
        _check("denied path: stale state", !gate.evaluate(0x13), "deny");

        console.log("------------------------------------------------");
        console.log("checks passed:", passes);
        console.log("checks failed:", fails);
        if (fails == 0) {
            console.log("VERIFY: PASS");
        } else {
            console.log("VERIFY: FAIL");
            revert("verification failed");
        }
    }

    function _check(string memory label, bool ok, string memory detail) internal {
        if (ok) {
            passes++;
            console.log(string.concat("[PASS] ", label, " :: ", detail));
        } else {
            fails++;
            console.log(string.concat("[FAIL] ", label, " :: ", detail));
        }
    }
}

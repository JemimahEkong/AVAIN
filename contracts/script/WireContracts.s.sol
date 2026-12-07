// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "forge-std/Script.sol";

import {ActivityLog} from "../src/ActivityLog.sol";
import {SchemeRegistry} from "../src/SchemeRegistry.sol";
import {CapabilityRegistry} from "../src/CapabilityRegistry.sol";
import {MigrationManager} from "../src/MigrationManager.sol";

/// @notice Step 10 of the AVAIN mainnet deployment: complete the wiring and the
///         pair-policy configuration exactly as the verified local stack does.
///
///         Order matters: ActivityLog writers must be set before any registry
///         write, and CapabilityRegistry.setMigrationManager can only be called
///         once (the contract then disables itself).
///
///         Env: DEPLOYER, AVAIN_ACTIVITY_LOG, AVAIN_SCHEME_REGISTRY,
///              AVAIN_CAPABILITY_REGISTRY, AVAIN_MIGRATION_MANAGER,
///              AVAIN_CONFIRM
contract WireContracts is Script {
    function run() external {
        require(block.chainid == 196, "refusing: chain id must be 196 (X Layer mainnet)");
        require(
            keccak256(bytes(vm.envOr("AVAIN_CONFIRM", string("")))) == keccak256(bytes("DEPLOY-MAINNET")),
            "refusing: set AVAIN_CONFIRM=DEPLOY-MAINNET"
        );

        ActivityLog activityLog = ActivityLog(vm.envAddress("AVAIN_ACTIVITY_LOG"));
        SchemeRegistry schemeRegistry = SchemeRegistry(vm.envAddress("AVAIN_SCHEME_REGISTRY"));
        CapabilityRegistry capabilities = CapabilityRegistry(vm.envAddress("AVAIN_CAPABILITY_REGISTRY"));
        address manager = vm.envAddress("AVAIN_MIGRATION_MANAGER");

        require(address(activityLog).code.length > 0, "ActivityLog has no code");
        require(address(schemeRegistry).code.length > 0, "SchemeRegistry has no code");
        require(address(capabilities).code.length > 0, "CapabilityRegistry has no code");
        require(manager.code.length > 0, "MigrationManager has no code");

        bytes32 ecdsa = keccak256("ECDSA-SECP256K1");
        bytes32 mldsa = keccak256("ML-DSA-65");
        bytes32 ed25519 = keccak256("Ed25519");

        vm.startBroadcast();

        // 10.1 every contract that records activity must be an allowed writer
        activityLog.setWriter(address(schemeRegistry), true);
        activityLog.setWriter(address(capabilities), true);
        activityLog.setWriter(manager, true);

        // 10.2 the registry accepts migrations only from this manager
        capabilities.setMigrationManager(manager);

        // 10.3 pair policies: the demo path and the downgrade that must be denied
        MigrationManager mm = MigrationManager(manager);
        mm.setPairPolicy(ecdsa, mldsa, true, false);
        mm.setPairPolicy(mldsa, ecdsa, true, false);
        mm.setPairPolicy(ecdsa, ed25519, true, false);

        vm.stopBroadcast();

        require(activityLog.isWriter(address(schemeRegistry)), "SchemeRegistry not a writer");
        require(activityLog.isWriter(address(capabilities)), "CapabilityRegistry not a writer");
        require(activityLog.isWriter(manager), "MigrationManager not a writer");
        require(capabilities.migrationManager() == manager, "manager not wired into registry");

        console.log("wiring complete: ActivityLog writers, CapabilityRegistry manager, pair policies");
    }
}

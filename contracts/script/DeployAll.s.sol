// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "forge-std/Script.sol";

import {ActivityLog} from "../src/ActivityLog.sol";
import {SchemeRegistry} from "../src/SchemeRegistry.sol";
import {CapabilityRegistry} from "../src/CapabilityRegistry.sol";

/// @notice Step 1-3 of the AVAIN mainnet deployment: ActivityLog,
///         SchemeRegistry, CapabilityRegistry, then the scheme catalogue.
///
///         Guarded three ways so it cannot fire by accident:
///           1. chain id must be 196 (mainnet);
///           2. AVAIN_CONFIRM must equal "DEPLOY-MAINNET";
///           3. broadcasting only happens when the caller passes --broadcast.
///
///         Scheme ids and levels mirror the verified local deployment exactly:
///           keccak("ECDSA-SECP256K1") level 1, keccak("Ed25519") level 2,
///           keccak("ML-DSA-65") level 3.
contract DeployAll is Script {
    string internal constant CONFIRM = "DEPLOY-MAINNET";

    function run() external {
        _requireMainnetAndConfirmation();

        address owner = vm.envOr("DEPLOY_OWNER", msg.sender);

        vm.startBroadcast();

        ActivityLog activityLog = new ActivityLog(owner);
        SchemeRegistry schemeRegistry = new SchemeRegistry(owner, activityLog);
        CapabilityRegistry capabilities = new CapabilityRegistry(schemeRegistry, activityLog, owner);

        // The registries record into ActivityLog, so they must be writers before
        // the catalogue is seeded (order matters: NotWriter otherwise).
        activityLog.setWriter(address(schemeRegistry), true);
        activityLog.setWriter(address(capabilities), true);

        schemeRegistry.registerScheme(keccak256("ECDSA-SECP256K1"), "ECDSA secp256k1", 1);
        schemeRegistry.registerScheme(keccak256("Ed25519"), "Ed25519", 2);
        schemeRegistry.registerScheme(keccak256("ML-DSA-65"), "ML-DSA-65", 3);

        vm.stopBroadcast();

        console.log("AVAIN_ACTIVITY_LOG=%s", address(activityLog));
        console.log("AVAIN_SCHEME_REGISTRY=%s", address(schemeRegistry));
        console.log("AVAIN_CAPABILITY_REGISTRY=%s", address(capabilities));
        console.log("AVAIN_OWNER=%s", owner);
    }

    function _requireMainnetAndConfirmation() internal view {
        require(block.chainid == 196, "refusing: chain id must be 196 (X Layer mainnet)");
        require(
            keccak256(bytes(vm.envOr("AVAIN_CONFIRM", string("")))) == keccak256(bytes(CONFIRM)),
            "refusing: set AVAIN_CONFIRM=DEPLOY-MAINNET"
        );
    }
}

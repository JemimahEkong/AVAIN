// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "forge-std/Script.sol";

import {ActivityLog} from "../src/ActivityLog.sol";
import {SchemeRegistry} from "../src/SchemeRegistry.sol";

/// @notice Step 2 of the AVAIN mainnet deployment: SchemeRegistry bound to the
///         ActivityLog deployed in step 1.
///
///         Previously this script hard-coded a local Anvil address, which would
///         silently point mainnet writes at an empty account. It now reads the
///         previous step's address from AVAIN_ACTIVITY_LOG and reverts if it is
///         missing or has no code.
contract DeploySchemeRegistry is Script {
    function run() external {
        require(block.chainid == 196, "refusing: chain id must be 196 (X Layer mainnet)");
        require(
            keccak256(bytes(vm.envOr("AVAIN_CONFIRM", string("")))) == keccak256(bytes("DEPLOY-MAINNET")),
            "refusing: set AVAIN_CONFIRM=DEPLOY-MAINNET"
        );

        address activityLogAddr = vm.envAddress("AVAIN_ACTIVITY_LOG");
        address owner = vm.envOr("DEPLOY_OWNER", msg.sender);
        require(activityLogAddr.code.length > 0, "ActivityLog has no code on this chain");

        vm.startBroadcast();
        SchemeRegistry schemeRegistry = new SchemeRegistry(owner, ActivityLog(activityLogAddr));
        vm.stopBroadcast();

        console.log("AVAIN_SCHEME_REGISTRY=%s", address(schemeRegistry));
    }
}

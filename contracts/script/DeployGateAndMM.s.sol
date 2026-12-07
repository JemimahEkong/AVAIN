// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "forge-std/Script.sol";

import {ActivityLog} from "../src/ActivityLog.sol";
import {SchemeRegistry} from "../src/SchemeRegistry.sol";
import {CapabilityRegistry} from "../src/CapabilityRegistry.sol";
import {MigrationManager} from "../src/MigrationManager.sol";
import {TapeoutPolicyGate} from "../src/TapeoutPolicyGate.sol";

/// @notice Step 8-9 of the AVAIN mainnet deployment: TapeoutPolicyGate bound
///         to the genuinely taped-out mainnet circuit, then MigrationManager
///         wired to the three registries and that gate.
///
///         Env: DEPLOYER, TAPEOUT_PROCESSOR, TAPEOUT_CIRCUIT_ID,
///              AVAIN_ACTIVITY_LOG, AVAIN_SCHEME_REGISTRY,
///              AVAIN_CAPABILITY_REGISTRY, DEPLOY_OWNER, AVAIN_CONFIRM
contract DeployGateAndMM is Script {
    function run() external {
        require(block.chainid == 196, "refusing: chain id must be 196 (X Layer mainnet)");
        require(
            keccak256(bytes(vm.envOr("AVAIN_CONFIRM", string("")))) == keccak256(bytes("DEPLOY-MAINNET")),
            "refusing: set AVAIN_CONFIRM=DEPLOY-MAINNET"
        );

        address processor = vm.envAddress("TAPEOUT_PROCESSOR");
        uint256 circuitId = vm.envUint("TAPEOUT_CIRCUIT_ID");
        address schemeRegistry = vm.envAddress("AVAIN_SCHEME_REGISTRY");
        address capabilityRegistry = vm.envAddress("AVAIN_CAPABILITY_REGISTRY");
        address activityLog = vm.envAddress("AVAIN_ACTIVITY_LOG");
        address owner = vm.envOr("DEPLOY_OWNER", msg.sender);

        require(processor.code.length > 0, "processor has no code on this chain");
        require(schemeRegistry.code.length > 0, "SchemeRegistry has no code");
        require(capabilityRegistry.code.length > 0, "CapabilityRegistry has no code");
        require(activityLog.code.length > 0, "ActivityLog has no code");

        // Read the digest from the live circuit instead of trusting a stored value.
        // netlist() returns an ABI-encoded bytes, so the raw returndata must be
        // decoded before hashing; hashing the envelope gives the wrong digest.
        (bool ok, bytes memory ret) =
            processor.staticcall(abi.encodeWithSignature("netlist(uint256)", circuitId));
        require(ok, "netlist() call failed");
        bytes memory netlist = abi.decode(ret, (bytes));
        bytes32 digest = keccak256(netlist);

        vm.startBroadcast();

        TapeoutPolicyGate gate = new TapeoutPolicyGate(processor, circuitId, digest);

        MigrationManager mm = new MigrationManager(
            gate,
            SchemeRegistry(schemeRegistry),
            CapabilityRegistry(capabilityRegistry),
            ActivityLog(activityLog),
            owner
        );

        vm.stopBroadcast();

        require(gate.netlistIntact(), "gate deployed but netlist no longer matches");
        require(address(mm.gate()) == address(gate), "MigrationManager bound to the wrong gate");

        console.log("AVAIN_POLICY_GATE=%s", address(gate));
        console.log("AVAIN_MIGRATION_MANAGER=%s", address(mm));
        console.log("AVAIN_POLICY_DIGEST=%s", vm.toString(digest));
    }
}

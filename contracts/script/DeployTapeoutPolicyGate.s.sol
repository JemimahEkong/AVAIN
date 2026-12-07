// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "forge-std/Script.sol";

import {TapeoutPolicyGate} from "../src/TapeoutPolicyGate.sol";

/// @notice Step 8a of the AVAIN mainnet deployment: deploy TapeoutPolicyGate
///         bound to the processor/circuit created in steps 4-6.
///
///         The constructor itself proves the integration on chain: it reverts
///         unless the processor has code, the circuit is 6-in/1-out/0-state and
///         the netlist hashes to the digest passed here. The digest is therefore
///         read from the live circuit, not hard-coded from a previous session.
///
///         Env: DEPLOYER, AVAIN_PROCESSOR, AVAIN_CIRCUIT_ID, AVAIN_CONFIRM
contract DeployTapeoutPolicyGate is Script {
    function run() external {
        require(block.chainid == 196, "refusing: chain id must be 196 (X Layer mainnet)");
        require(
            keccak256(bytes(vm.envOr("AVAIN_CONFIRM", string("")))) == keccak256(bytes("DEPLOY-MAINNET")),
            "refusing: set AVAIN_CONFIRM=DEPLOY-MAINNET"
        );

        address processor = vm.envAddress("AVAIN_PROCESSOR");
        uint256 circuitId = vm.envUint("AVAIN_CIRCUIT_ID");
        require(processor.code.length > 0, "processor has no code on this chain");
        require(circuitId != 0, "AVAIN_CIRCUIT_ID is zero");

        // Read the digest from the live circuit; the gate re-derives it too.
        // netlist() returns an ABI-encoded bytes: decode before hashing.
        (bool ok, bytes memory ret) =
            processor.staticcall(abi.encodeWithSignature("netlist(uint256)", circuitId));
        require(ok, "netlist() call failed");
        bytes memory netlist = abi.decode(ret, (bytes));
        bytes32 digest = keccak256(netlist);

        vm.startBroadcast();
        TapeoutPolicyGate gate = new TapeoutPolicyGate(processor, circuitId, digest);
        vm.stopBroadcast();

        require(gate.netlistIntact(), "gate deployed but netlist no longer matches");
        console.log("AVAIN_POLICY_GATE=%s", address(gate));
        console.log("AVAIN_POLICY_DIGEST=%s", vm.toString(digest));
    }
}

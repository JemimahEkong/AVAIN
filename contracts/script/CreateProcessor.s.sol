// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "forge-std/Script.sol";

import {ITapeoutFactory, ITapeoutCircuits} from "../src/tapeout/ITapeout.sol";

interface IERC20Approve {
    function approve(address spender, uint256 amount) external returns (bool);
    function allowance(address owner, address spender) external view returns (uint256);
}

/// @notice Step 4 of the AVAIN mainnet deployment: create AVAIN's own genuine
///         TapeOut processor through the real factory on X Layer mainnet.
///
///         The factory charges `deployFee()` in BEM (8 decimals), not in native
///         OKB, so the script approves BEM for the factory first. This mirrors
///         the verified local rehearsal exactly; only the network changes.
///
///         Env:
///           DEPLOYER, TAPEOUT_FACTORY, BEM_TOKEN, AVAIN_CONFIRM
///           AVAIN_CPU_SUPPLY     (default 100000)
///           AVAIN_CPU_MINT_PRICE (default 0: our own transistors, paid in BEM)
///           AVAIN_CPU_NAME / AVAIN_CPU_SYMBOL / AVAIN_CPU_STORY
contract CreateProcessor is Script {
    string internal constant CONFIRM = "DEPLOY-MAINNET";
    uint256 internal constant MAX_UINT = type(uint256).max;

    function run() external {
        require(block.chainid == 196, "refusing: chain id must be 196 (X Layer mainnet)");
        require(
            keccak256(bytes(vm.envOr("AVAIN_CONFIRM", string("")))) == keccak256(bytes(CONFIRM)),
            "refusing: set AVAIN_CONFIRM=DEPLOY-MAINNET"
        );

        address deployer = vm.envAddress("DEPLOYER");
        address factory = vm.envAddress("TAPEOUT_FACTORY");
        address bem = vm.envAddress("BEM_TOKEN");

        require(deployer != address(0), "DEPLOYER is zero");
        require(factory != address(0), "TAPEOUT_FACTORY is zero");
        require(bem != address(0), "BEM_TOKEN is zero");
        require(factory.code.length > 0, "factory has no code on this chain");

        ITapeoutFactory tapeout = ITapeoutFactory(factory);
        require(!tapeout.isSealed(), "factory is sealed: cannot create a processor");

        uint256 deployFee = tapeout.deployFee();
        uint256 cpuCountBefore = tapeout.cpuCount();

        if (deployFee > 0) {
            uint256 allowance = IERC20Approve(bem).allowance(deployer, factory);
            if (allowance < deployFee) {
                vm.startBroadcast();
                IERC20Approve(bem).approve(factory, MAX_UINT);
                vm.stopBroadcast();
                console.log("approved BEM for factory: %s", MAX_UINT);
            }
        }

        vm.startBroadcast();
        (address transistors, address circuits) = tapeout.createCPU(
            vm.envOr("AVAIN_CPU_NAME", string("AVAIN Policy")),
            vm.envOr("AVAIN_CPU_SYMBOL", string("AVPOL")),
            vm.envOr("AVAIN_CPU_STORY", string("AVAIN cryptographic migration policy")),
            vm.envOr("AVAIN_CPU_SUPPLY", uint256(100000)),
            vm.envOr("AVAIN_CPU_MINT_PRICE", uint256(0))
        );
        vm.stopBroadcast();

        require(tapeout.cpuCount() == cpuCountBefore + 1, "cpuCount did not advance");
        require(tapeout.isCPU(circuits), "factory did not register the new processor");
        require(ITapeoutCircuits(circuits).transistors() == transistors, "transistors mismatch");

        console.log("AVAIN_PROCESSOR=%s", circuits);
        console.log("AVAIN_TRANSISTORS=%s", transistors);
        console.log("AVAIN_CPU_INDEX=%s", tapeout.cpuCount() - 1);
    }
}

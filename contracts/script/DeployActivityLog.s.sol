// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import "../src/ActivityLog.sol";

contract DeployActivityLog is Script {
    function run() external {
        // Start broadcasting so that `new ActivityLog()` actually sends a transaction
        vm.startBroadcast();
        // Deploy ActivityLog with deployer as initialOwner
        ActivityLog activityLog = new ActivityLog(msg.sender);
        // The new operator should now send a transaction
        emit ActivityLogDeployed(address(activityLog));
        vm.stopBroadcast();
    }

    event ActivityLogDeployed(address indexed contractAddress);
}

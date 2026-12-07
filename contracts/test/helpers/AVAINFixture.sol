// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";

import {ActivityLog} from "../../src/ActivityLog.sol";
import {CapabilityRegistry} from "../../src/CapabilityRegistry.sol";
import {MigrationManager} from "../../src/MigrationManager.sol";
import {PolicySpec} from "../../src/PolicySpec.sol";
import {SchemeRegistry} from "../../src/SchemeRegistry.sol";
import {TapeoutPolicyGate} from "../../src/TapeoutPolicyGate.sol";
import {LocalNandProcessor} from "./LocalNandProcessor.sol";

/// @notice Shared local stack for the Stage 3 suites: real registries, real
///         manager, real gate, and a local NAND processor that runs the same 70
///         netlist bytes that were taped out on the fork.
abstract contract AVAINFixture is Test {
    ActivityLog internal activityLog;
    SchemeRegistry internal schemeRegistry;
    CapabilityRegistry internal capabilities;
    LocalNandProcessor internal processor;
    TapeoutPolicyGate internal gate;
    MigrationManager internal manager;

    bytes32 internal constant ECDSA = keccak256("ECDSA_SECP256K1");
    bytes32 internal constant ED25519 = keccak256("ED25519");
    bytes32 internal constant RSA2048 = keccak256("RSA_2048");
    bytes32 internal constant MLDSA = keccak256("ML_DSA_65");
    bytes32 internal constant SLHDSA = keccak256("SLH_DSA_SHA2_128S");
    bytes32 internal constant MLKEM = keccak256("ML_KEM_768");
    bytes32 internal constant UNKNOWN_SCHEME = keccak256("NOT_A_REAL_SCHEME");

    function _deployStack() internal {
        activityLog = new ActivityLog(address(this));
        schemeRegistry = new SchemeRegistry(address(this), activityLog);
        capabilities = new CapabilityRegistry(schemeRegistry, activityLog, address(this));
        processor = new LocalNandProcessor(PolicySpec.NETLIST, PolicySpec.N_IN, PolicySpec.N_OUT);
        gate = new TapeoutPolicyGate(address(processor), 1, PolicySpec.digest());
        manager = new MigrationManager(gate, schemeRegistry, capabilities, activityLog, address(this));

        capabilities.setMigrationManager(address(manager));

        activityLog.setWriter(address(schemeRegistry), true);
        activityLog.setWriter(address(capabilities), true);
        activityLog.setWriter(address(manager), true);
    }

    function _seedSchemes() internal {
        schemeRegistry.registerScheme(ECDSA, "ECDSA secp256k1", 20);
        schemeRegistry.registerScheme(ED25519, "Ed25519", 30);
        schemeRegistry.registerScheme(RSA2048, "RSA-2048", 25);
        schemeRegistry.registerScheme(MLDSA, "ML-DSA-65", 80);
        schemeRegistry.registerScheme(SLHDSA, "SLH-DSA-SHA2-128s", 90);
        schemeRegistry.registerScheme(MLKEM, "ML-KEM-768", 70);
    }

    /// @dev The demo policy: ECDSA may move to ML-DSA; the reverse is a
    ///      downgrade and is not authorised by default.
    function _seedPairs() internal {
        manager.setPairPolicy(ECDSA, MLDSA, true, false);
        manager.setPairPolicy(MLDSA, ECDSA, true, false);
        manager.setPairPolicy(ECDSA, SLHDSA, true, false);
        manager.setPairPolicy(SLHDSA, MLDSA, true, false);
    }
}

/// @notice A contract subject: registers itself as a `Contract` capability
///         holder by calling the registry through a normal message call.
contract ContractSubject {
    function forward(address target, bytes calldata data) external returns (bytes memory) {
        (bool ok, bytes memory result) = target.call(data);
        require(ok, "contract subject call failed");
        return result;
    }
}

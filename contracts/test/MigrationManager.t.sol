// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {console} from "forge-std/console.sol";

import {AVAINFixture} from "./helpers/AVAINFixture.sol";
import {LocalNandProcessor, ReentrantProcessor} from "./helpers/LocalNandProcessor.sol";
import {ActivityLog} from "../src/ActivityLog.sol";
import {CapabilityRegistry} from "../src/CapabilityRegistry.sol";
import {MigrationManager} from "../src/MigrationManager.sol";
import {PolicySpec} from "../src/PolicySpec.sol";
import {SchemeRegistry} from "../src/SchemeRegistry.sol";
import {TapeoutPolicyGate} from "../src/TapeoutPolicyGate.sol";

contract MigrationManagerTest is AVAINFixture {
    address internal constant ALICE = address(0xA11CE);
    address internal constant BOB = address(0xB0B);

    bytes32 internal constant TWIN = keccak256("TWIN_OF_MLDSA");

    function setUp() public {
        _deployStack();
        _seedSchemes();
        _seedPairs();

        vm.prank(ALICE);
        capabilities.declare(ECDSA);
    }

    // ------------------------------------------------------------- happy path

    function test_requestMigration_recordsPendingWithPolicyBits() public {
        uint64 expectedExpiry = uint64(block.timestamp) + manager.DEFAULT_TTL();

        vm.expectEmit(true, true, true, true, address(manager));
        emit MigrationManager.MigrationRequested(
            1, ALICE, ECDSA, MLDSA, bytes1(0x33), true, expectedExpiry
        );

        vm.prank(ALICE);
        uint256 requestId = manager.requestMigration(MLDSA);

        assertEq(requestId, 1);

        MigrationManager.Request memory request = manager.getRequest(requestId);
        assertEq(request.account, ALICE);
        assertEq(request.fromScheme, ECDSA);
        assertEq(request.toScheme, MLDSA);
        assertEq(request.fromKeyVersion, 1);
        assertEq(request.requestedAt, block.timestamp);
        assertEq(request.expiresAt, expectedExpiry);
        assertEq(uint8(request.status), uint8(MigrationManager.Status.Pending));
        assertEq(manager.openRequestOf(ALICE), requestId);
        assertEq(manager.requestCount(), 1);
    }

    function test_executeMigration_appliesAndBumpsKeyVersion() public {
        vm.startPrank(ALICE);
        uint256 requestId = manager.requestMigration(MLDSA);

        uint32 keyVersion = manager.executeMigration(requestId);
        vm.stopPrank();

        assertEq(keyVersion, 2);
        assertEq(capabilities.activeSchemeOf(ALICE), MLDSA);
        assertEq(capabilities.keyVersionOf(ALICE), 2);
        assertEq(capabilities.declarationCount(ALICE), 2, "target declaration added");
        assertTrue(capabilities.hasDeclared(ALICE, MLDSA));
        assertEq(uint8(manager.statusOf(requestId)), uint8(MigrationManager.Status.Executed));
        assertEq(manager.openRequestOf(ALICE), 0, "open request cleared");
    }

    function test_executeMigration_logsActivity() public {
        vm.startPrank(ALICE);
        uint256 requestId = manager.requestMigration(MLDSA);
        manager.executeMigration(requestId);
        vm.stopPrank();

        ActivityLog.Entry[] memory entries = activityLog.recent(2);
        assertEq(entries[0].kind, uint8(ActivityLog.Kind.MigrationExecuted));
        assertEq(entries[0].subject, ALICE);
        assertEq(entries[0].a, ECDSA);
        assertEq(entries[0].b, MLDSA);
        assertEq(entries[0].ref, requestId);

        assertEq(entries[1].kind, uint8(ActivityLog.Kind.MigrationRequested));
        assertEq(entries[1].ref, requestId);
    }

    function test_executeMigration_emitsBits() public {
        vm.startPrank(ALICE);
        uint256 requestId = manager.requestMigration(MLDSA);

        vm.expectEmit(true, true, true, true, address(manager));
        emit MigrationManager.MigrationExecuted(requestId, ALICE, ECDSA, MLDSA, bytes1(0x33), 2);
        manager.executeMigration(requestId);
        vm.stopPrank();
    }

    // ---------------------------------------------------------- authorisation

    function test_executeMigration_onlyRequestOwner() public {
        vm.prank(ALICE);
        uint256 requestId = manager.requestMigration(MLDSA);

        vm.prank(BOB);
        vm.expectRevert(
            abi.encodeWithSelector(MigrationManager.NotRequestOwner.selector, requestId, BOB)
        );
        manager.executeMigration(requestId);

        assertEq(capabilities.activeSchemeOf(ALICE), ECDSA);
    }

    function test_executeMigration_ownerCannotExecuteForUser() public {
        vm.prank(ALICE);
        uint256 requestId = manager.requestMigration(MLDSA);

        // The deployer/owner holds every admin role in this suite and still
        // cannot move ALICE's key version.
        vm.expectRevert(
            abi.encodeWithSelector(
                MigrationManager.NotRequestOwner.selector, requestId, address(this)
            )
        );
        manager.executeMigration(requestId);
    }

    function test_executeMigration_unknownRequest() public {
        vm.prank(ALICE);
        vm.expectRevert(
            abi.encodeWithSelector(MigrationManager.UnknownRequest.selector, 42)
        );
        manager.executeMigration(42);
    }

    function test_executeMigration_cannotReplay() public {
        vm.startPrank(ALICE);
        uint256 requestId = manager.requestMigration(MLDSA);
        manager.executeMigration(requestId);

        vm.expectRevert(
            abi.encodeWithSelector(
                MigrationManager.RequestNotPending.selector,
                requestId,
                MigrationManager.Status.Executed
            )
        );
        manager.executeMigration(requestId);
        vm.stopPrank();

        assertEq(capabilities.keyVersionOf(ALICE), 2, "version bumped exactly once");
    }

    function test_cancelMigration() public {
        vm.startPrank(ALICE);
        uint256 requestId = manager.requestMigration(MLDSA);

        vm.expectEmit(true, true, false, true, address(manager));
        emit MigrationManager.MigrationCancelled(requestId, ALICE);
        manager.cancelMigration(requestId);
        vm.stopPrank();

        assertEq(uint8(manager.statusOf(requestId)), uint8(MigrationManager.Status.Cancelled));
        assertEq(manager.openRequestOf(ALICE), 0);

        vm.prank(ALICE);
        vm.expectRevert(
            abi.encodeWithSelector(
                MigrationManager.RequestNotPending.selector,
                requestId,
                MigrationManager.Status.Cancelled
            )
        );
        manager.executeMigration(requestId);
    }

    function test_cancelMigration_strangerCannot() public {
        vm.prank(ALICE);
        uint256 requestId = manager.requestMigration(MLDSA);

        vm.prank(BOB);
        vm.expectRevert(
            abi.encodeWithSelector(MigrationManager.NotRequestOwner.selector, requestId, BOB)
        );
        manager.cancelMigration(requestId);
    }

    // -------------------------------------------------------- denied requests

    function test_deniedRequest_cannotExecute() public {
        manager.setPairPolicy(ECDSA, ED25519, false, false);

        vm.expectEmit(true, true, true, true, address(manager));
        emit MigrationManager.MigrationRequested(
            1, ALICE, ECDSA, ED25519, bytes1(0x31), false, uint64(block.timestamp) + 3 days
        );

        vm.prank(ALICE);
        uint256 requestId = manager.requestMigration(ED25519);

        assertEq(uint8(manager.statusOf(requestId)), uint8(MigrationManager.Status.Denied));
        assertEq(manager.openRequestOf(ALICE), 0, "a refusal does not block a new request");

        ActivityLog.Entry[] memory entries = activityLog.recent(1);
        assertEq(entries[0].kind, uint8(ActivityLog.Kind.MigrationDenied));

        vm.prank(ALICE);
        vm.expectRevert(
            abi.encodeWithSelector(
                MigrationManager.RequestNotPending.selector,
                requestId,
                MigrationManager.Status.Denied
            )
        );
        manager.executeMigration(requestId);

        assertEq(capabilities.activeSchemeOf(ALICE), ECDSA);
        assertEq(capabilities.keyVersionOf(ALICE), 1);
    }

    function test_deniedRequest_unregisteredTargetIsStructural() public {
        vm.prank(ALICE);
        vm.expectRevert(
            abi.encodeWithSelector(MigrationManager.SchemeNotRegistered.selector, UNKNOWN_SCHEME)
        );
        manager.requestMigration(UNKNOWN_SCHEME);

        assertEq(manager.requestCount(), 0, "no request recorded");
    }

    function test_requestMigration_deniedWhenTargetDeactivated() public {
        schemeRegistry.setSchemeActive(MLDSA, false);

        vm.prank(ALICE);
        uint256 requestId = manager.requestMigration(MLDSA);

        assertEq(uint8(manager.statusOf(requestId)), uint8(MigrationManager.Status.Denied));
        // toRegistered cleared, everything else still true: 0x33 & ~0x01
        (, bytes1 bits,) = manager.previewRequest(requestId);
        assertEq(uint8(bits), 0x32);
    }

    function test_requestMigration_deniedOnUnauthorisedDowngrade() public {
        vm.startPrank(ALICE);
        uint256 up = manager.requestMigration(MLDSA);
        manager.executeMigration(up);

        // ECDSA -> ML-DSA was allowed; ML-DSA -> ECDSA is a downgrade and the
        // pair policy has not authorised it.
        vm.expectEmit(true, true, true, true, address(manager));
        emit MigrationManager.MigrationRequested(
            2, ALICE, MLDSA, ECDSA, bytes1(0x37), false, uint64(block.timestamp) + 3 days
        );
        uint256 down = manager.requestMigration(ECDSA);
        vm.stopPrank();

        assertEq(uint8(manager.statusOf(down)), uint8(MigrationManager.Status.Denied));
        assertEq(capabilities.activeSchemeOf(ALICE), MLDSA, "downgrade refused");
        assertEq(capabilities.keyVersionOf(ALICE), 2);
    }

    function test_downgradeCanBeAuthorised() public {
        manager.setPairPolicy(MLDSA, ECDSA, true, true);

        vm.startPrank(ALICE);
        manager.executeMigration(manager.requestMigration(MLDSA));
        uint256 down = manager.requestMigration(ECDSA);
        assertEq(uint8(manager.statusOf(down)), uint8(MigrationManager.Status.Pending));

        uint32 keyVersion = manager.executeMigration(down);
        vm.stopPrank();

        assertEq(capabilities.activeSchemeOf(ALICE), ECDSA);
        assertEq(keyVersion, 3);
    }

    // ------------------------------------------------ re-evaluation on execute

    function test_executeMigration_rechecksPolicy() public {
        vm.prank(ALICE);
        uint256 requestId = manager.requestMigration(MLDSA);

        // The pair is revoked after the request was accepted.
        manager.setPairPolicy(ECDSA, MLDSA, false, false);

        vm.prank(ALICE);
        vm.expectRevert(
            abi.encodeWithSelector(MigrationManager.PolicyDenied.selector, requestId, bytes1(0x31))
        );
        manager.executeMigration(requestId);

        assertEq(capabilities.activeSchemeOf(ALICE), ECDSA, "no partial update");
        assertEq(capabilities.keyVersionOf(ALICE), 1);
        assertEq(uint8(manager.statusOf(requestId)), uint8(MigrationManager.Status.Pending));
    }

    function test_executeMigration_deniedWhenTargetDeactivated() public {
        vm.prank(ALICE);
        uint256 requestId = manager.requestMigration(MLDSA);

        schemeRegistry.setSchemeActive(MLDSA, false);

        vm.prank(ALICE);
        vm.expectRevert(
            abi.encodeWithSelector(MigrationManager.PolicyDenied.selector, requestId, bytes1(0x32))
        );
        manager.executeMigration(requestId);

        assertEq(capabilities.activeSchemeOf(ALICE), ECDSA);
    }

    function test_executeMigration_expiredRequestIsDenied() public {
        vm.prank(ALICE);
        uint256 requestId = manager.requestMigration(MLDSA);

        vm.warp(block.timestamp + manager.DEFAULT_TTL() + 1);

        vm.prank(ALICE);
        vm.expectRevert(
            abi.encodeWithSelector(MigrationManager.PolicyDenied.selector, requestId, bytes1(0x13))
        );
        manager.executeMigration(requestId);

        assertEq(capabilities.activeSchemeOf(ALICE), ECDSA);
    }

    function test_requestMigration_supersedesExpiredRequest() public {
        vm.startPrank(ALICE);
        uint256 first = manager.requestMigration(MLDSA);

        vm.warp(block.timestamp + manager.DEFAULT_TTL() + 1);

        vm.expectEmit(true, true, false, true, address(manager));
        emit MigrationManager.MigrationSuperseded(first, 2);
        uint256 second = manager.requestMigration(SLHDSA);
        vm.stopPrank();

        assertEq(uint8(manager.statusOf(first)), uint8(MigrationManager.Status.Superseded));
        assertEq(uint8(manager.statusOf(second)), uint8(MigrationManager.Status.Pending));
        assertEq(manager.openRequestOf(ALICE), second);
    }

    function test_requestMigration_blockedWhilePending() public {
        vm.startPrank(ALICE);
        uint256 first = manager.requestMigration(MLDSA);

        vm.expectRevert(
            abi.encodeWithSelector(MigrationManager.RequestAlreadyPending.selector, first)
        );
        manager.requestMigration(SLHDSA);
        vm.stopPrank();

        assertEq(manager.requestCount(), 1);
    }

    // ------------------------------------------------------ request validation

    function test_requestMigration_sameScheme() public {
        vm.prank(ALICE);
        vm.expectRevert(abi.encodeWithSelector(MigrationManager.SameScheme.selector, ECDSA));
        manager.requestMigration(ECDSA);
    }

    function test_requestMigration_unregisteredAccount() public {
        vm.prank(BOB);
        vm.expectRevert(
            abi.encodeWithSelector(MigrationManager.AccountNotRegistered.selector, BOB)
        );
        manager.requestMigration(MLDSA);
    }

    function test_requestMigration_invalidTtl() public {
        vm.startPrank(ALICE);

        vm.expectRevert(abi.encodeWithSelector(MigrationManager.InvalidTtl.selector, 0));
        manager.requestMigrationWithTtl(MLDSA, 0);

        uint64 tooLong = manager.MAX_TTL() + 1;
        vm.expectRevert(abi.encodeWithSelector(MigrationManager.InvalidTtl.selector, tooLong));
        manager.requestMigrationWithTtl(MLDSA, tooLong);

        vm.stopPrank();
    }

    function test_requestMigration_ttlIsHonoured() public {
        vm.prank(ALICE);
        uint256 requestId = manager.requestMigrationWithTtl(MLDSA, 1 hours);

        assertEq(manager.getRequest(requestId).expiresAt, block.timestamp + 1 hours);
    }

    function test_requestMigration_boundedDeclarations() public {
        uint256 max = capabilities.MAX_SCHEMES_PER_SUBJECT();

        for (uint256 i = 0; i < max - 1; i++) {
            bytes32 id = keccak256(abi.encode("extra", i));
            schemeRegistry.registerScheme(id, "extra", 10 + uint8(i));
            vm.prank(ALICE);
            capabilities.declare(id);
        }

        assertEq(capabilities.declarationCount(ALICE), max, "set full");
        manager.setPairPolicy(ECDSA, MLDSA, true, false);

        vm.prank(ALICE);
        vm.expectRevert(
            abi.encodeWithSelector(MigrationManager.TooManyDeclarations.selector, ALICE)
        );
        manager.requestMigration(MLDSA);
    }

    // -------------------------------------------------------------- TapeOut

    function test_tapeoutFailure_requestReverts() public {
        processor.setRevertEval(true);

        vm.prank(ALICE);
        vm.expectRevert();
        manager.requestMigration(MLDSA);

        assertEq(manager.requestCount(), 0, "fail closed: nothing recorded");
    }

    function test_tapeoutFailure_executeRevertsAndLeavesState() public {
        vm.prank(ALICE);
        uint256 requestId = manager.requestMigration(MLDSA);

        processor.setRevertEval(true);

        vm.prank(ALICE);
        vm.expectRevert();
        manager.executeMigration(requestId);

        assertEq(capabilities.activeSchemeOf(ALICE), ECDSA);
        assertEq(capabilities.keyVersionOf(ALICE), 1);
        assertEq(uint8(manager.statusOf(requestId)), uint8(MigrationManager.Status.Pending));
    }

    function test_gate_digestPinning() public {
        bytes32 wrongDigest = keccak256("not the policy netlist");

        vm.expectRevert(
            abi.encodeWithSelector(
                TapeoutPolicyGate.NetlistDigestMismatch.selector, wrongDigest, PolicySpec.digest()
            )
        );
        new TapeoutPolicyGate(address(processor), 1, wrongDigest);

        assertEq(gate.netlistDigest(), PolicySpec.digest());
        assertTrue(gate.netlistIntact(), "netlist on the processor still matches");
    }

    function test_gate_processorWithoutCode() public {
        vm.expectRevert(
            abi.encodeWithSelector(TapeoutPolicyGate.ProcessorHasNoCode.selector, address(0x1234))
        );
        new TapeoutPolicyGate(address(0x1234), 1, PolicySpec.digest());
    }

    function test_evaluateBits_matchesReferenceOnAllRows() public view {
        for (uint16 v = 0; v < 64; v++) {
            bool expected = _reference(uint8(v));
            assertEq(manager.evaluateBits(bytes1(uint8(v))), expected, "circuit table");
        }
    }

    // ------------------------------------------------------------- reentrancy

    function test_reentrancy_blocked() public {
        ActivityLog log2 = new ActivityLog(address(this));
        SchemeRegistry schemes2 = new SchemeRegistry(address(this), log2);
        CapabilityRegistry caps2 = new CapabilityRegistry(schemes2, log2, address(this));
        ReentrantProcessor proc2 =
            new ReentrantProcessor(PolicySpec.NETLIST, PolicySpec.N_IN, PolicySpec.N_OUT);
        TapeoutPolicyGate gate2 =
            new TapeoutPolicyGate(address(proc2), 1, PolicySpec.digest());
        MigrationManager manager2 =
            new MigrationManager(gate2, schemes2, caps2, log2, address(this));

        caps2.setMigrationManager(address(manager2));
        log2.setWriter(address(schemes2), true);
        log2.setWriter(address(caps2), true);
        log2.setWriter(address(manager2), true);

        schemes2.registerScheme(ECDSA, "ECDSA", 20);
        schemes2.registerScheme(MLDSA, "ML-DSA-65", 80);
        manager2.setPairPolicy(ECDSA, MLDSA, true, false);

        vm.prank(ALICE);
        caps2.declare(ECDSA);

        vm.prank(ALICE);
        uint256 requestId = manager2.requestMigration(MLDSA);

        // From inside `eval`, the processor tries to execute the same request.
        proc2.setReentry(address(manager2), requestId);

        vm.prank(ALICE);
        vm.expectRevert();
        manager2.executeMigration(requestId);

        assertEq(caps2.activeSchemeOf(ALICE), ECDSA, "no state change from the callback");
        assertEq(caps2.keyVersionOf(ALICE), 1);
        assertEq(uint8(manager2.statusOf(requestId)), uint8(MigrationManager.Status.Pending));
    }

    // ---------------------------------------------------------------- preview

    function test_previewMigration_reportsBits() public view {
        (bool allow, bytes1 inputs) = manager.previewMigration(ALICE, MLDSA);
        assertTrue(allow);
        assertEq(uint8(inputs), 0x33);
    }

    function test_previewMigrationDetailed_flags() public view {
        (bool allow, bytes1 inputs, bool[6] memory satisfied) =
            manager.previewMigrationDetailed(ALICE, MLDSA);

        assertTrue(allow);
        assertEq(uint8(inputs), 0x33);
        assertTrue(satisfied[0], "toRegistered");
        assertTrue(satisfied[1], "permitted");
        assertFalse(satisfied[2], "not a downgrade");
        assertFalse(satisfied[3], "downgradeAllowed unused");
        assertTrue(satisfied[4], "fromRegistered");
        assertTrue(satisfied[5], "stateValid");
    }

    function test_previewMigration_unknownAccount() public view {
        (bool allow, bytes1 inputs) = manager.previewMigration(BOB, MLDSA);
        assertFalse(allow);
        assertEq(uint8(inputs), 0);
    }

    function test_previewRequest_tracksExecutionState() public {
        vm.startPrank(ALICE);
        uint256 requestId = manager.requestMigration(MLDSA);

        (bool allowBefore,,) = manager.previewRequest(requestId);
        assertTrue(allowBefore);

        manager.executeMigration(requestId);

        (bool allowAfter, bytes1 inputs,) = manager.previewRequest(requestId);
        assertFalse(allowAfter, "executed request is no longer executable");
        // The request pinned key version 1; the account is now at 2, so the
        // freshness bit is cleared and the trace shows exactly why.
        assertEq(uint8(inputs), 0x13, "stateValid cleared after execution");
        vm.stopPrank();
    }

    // ------------------------------------------------------------ admin/fuzz

    function test_setPairPolicy_onlyOwner() public {
        vm.prank(ALICE);
        vm.expectRevert();
        manager.setPairPolicy(ECDSA, MLDSA, true, true);

        assertFalse(manager.pairPolicy(ECDSA, MLDSA).downgradeAllowed);
    }

    function test_setPairPolicy_rejectsUnknownScheme() public {
        vm.expectRevert(
            abi.encodeWithSelector(MigrationManager.SchemeNotRegistered.selector, UNKNOWN_SCHEME)
        );
        manager.setPairPolicy(ECDSA, UNKNOWN_SCHEME, true, true);
    }

    function testFuzz_requestMigration_unknownSchemeReverts(bytes32 schemeId) public {
        vm.assume(!schemeRegistry.isRegistered(schemeId));

        vm.prank(ALICE);
        vm.expectRevert(
            abi.encodeWithSelector(MigrationManager.SchemeNotRegistered.selector, schemeId)
        );
        manager.requestMigration(schemeId);
    }

    function test_gas_flow() public {
        uint256 g = gasleft();
        vm.prank(ALICE);
        capabilities.declare(MLDSA);
        uint256 declareGas = g - gasleft();

        g = gasleft();
        vm.prank(ALICE);
        uint256 requestId = manager.requestMigration(MLDSA);
        uint256 requestGas = g - gasleft();

        g = gasleft();
        vm.prank(ALICE);
        manager.executeMigration(requestId);
        uint256 executeGas = g - gasleft();

        console.log("declare  ", declareGas);
        console.log("request  ", requestGas);
        console.log("execute  ", executeGas);

        assertLt(requestGas, 400_000, "request stays cheap");
        assertLt(executeGas, 400_000, "execute stays cheap");
    }

    // ------------------------------------------------------------- internals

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

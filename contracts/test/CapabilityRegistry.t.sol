// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {AVAINFixture, ContractSubject} from "./helpers/AVAINFixture.sol";
import {ActivityLog} from "../src/ActivityLog.sol";
import {CapabilityRegistry} from "../src/CapabilityRegistry.sol";
import {SchemeRegistry} from "../src/SchemeRegistry.sol";

contract CapabilityRegistryTest is AVAINFixture {
    address internal constant ALICE = address(0xA11CE);
    address internal constant BOB = address(0xB0B);

    function setUp() public {
        _deployStack();
        _seedSchemes();
    }

    // ------------------------------------------------------- account subjects

    function test_declare_registersAccount() public {
        vm.prank(ALICE);
        capabilities.declare(ECDSA);

        (
            CapabilityRegistry.SubjectKind kind,
            bytes32 active,
            uint32 keyVersion,
            bool registered,
            uint64 updatedAt
        ) = capabilities.subjectInfo(ALICE);

        assertEq(uint8(kind), uint8(CapabilityRegistry.SubjectKind.Account), "EOA => Account");
        assertEq(active, ECDSA, "first declaration becomes active");
        assertEq(keyVersion, 1, "key version starts at 1");
        assertTrue(registered);
        assertEq(updatedAt, block.timestamp);
        assertEq(capabilities.subjectCount(), 1);
    }

    function test_declare_emitsEventAndLogs() public {
        vm.expectEmit(true, true, false, true, address(capabilities));
        emit CapabilityRegistry.CapabilityDeclared(
            ALICE, ECDSA, CapabilityRegistry.SubjectKind.Account, ALICE
        );

        vm.prank(ALICE);
        capabilities.declare(ECDSA);

        ActivityLog.Entry[] memory entries = activityLog.recent(1);
        assertEq(entries[0].kind, uint8(ActivityLog.Kind.CapabilityDeclared));
        assertEq(entries[0].subject, ALICE);
        assertEq(entries[0].a, ECDSA);
    }

    function test_declare_rejectsDuplicate() public {
        vm.startPrank(ALICE);
        capabilities.declare(ECDSA);

        vm.expectRevert(
            abi.encodeWithSelector(
                CapabilityRegistry.AlreadyDeclared.selector, ALICE, ECDSA
            )
        );
        capabilities.declare(ECDSA);
        vm.stopPrank();

        assertEq(capabilities.declarationCount(ALICE), 1, "no duplicate entry");
    }

    function test_declare_rejectsUnknownScheme() public {
        vm.prank(ALICE);
        vm.expectRevert(
            abi.encodeWithSelector(
                CapabilityRegistry.SchemeNotAvailable.selector, UNKNOWN_SCHEME
            )
        );
        capabilities.declare(UNKNOWN_SCHEME);

        assertFalse(capabilities.isRegisteredSubject(ALICE), "failed declare registers nothing");
    }

    function test_declare_rejectsZeroScheme() public {
        vm.prank(ALICE);
        vm.expectRevert(
            abi.encodeWithSelector(CapabilityRegistry.SchemeNotAvailable.selector, bytes32(0))
        );
        capabilities.declare(bytes32(0));
    }

    function test_declare_rejectsInactiveScheme() public {
        schemeRegistry.setSchemeActive(MLDSA, false);

        vm.prank(ALICE);
        vm.expectRevert(
            abi.encodeWithSelector(CapabilityRegistry.SchemeNotAvailable.selector, MLDSA)
        );
        capabilities.declare(MLDSA);
    }

    function test_declareMany_declaresAll() public {
        bytes32[] memory ids = new bytes32[](3);
        ids[0] = ECDSA;
        ids[1] = MLDSA;
        ids[2] = SLHDSA;

        vm.prank(ALICE);
        capabilities.declareMany(ids);

        assertEq(capabilities.declarationCount(ALICE), 3);
        assertTrue(capabilities.hasDeclared(ALICE, SLHDSA));
    }

    // ------------------------------------------------------ contract subjects

    function test_declare_registersContract() public {
        ContractSubject subject = new ContractSubject();

        subject.forward(
            address(capabilities),
            abi.encodeCall(CapabilityRegistry.declare, (MLDSA))
        );

        (
            CapabilityRegistry.SubjectKind kind,
            bytes32 active,
            uint32 keyVersion,
            bool registered
        ) = _info(address(subject));

        assertEq(uint8(kind), uint8(CapabilityRegistry.SubjectKind.Contract), "code => Contract");
        assertEq(active, MLDSA);
        assertEq(keyVersion, 1);
        assertTrue(registered);
    }

    function test_subjectKind_isStoredNotRecomputed() public {
        ContractSubject subject = new ContractSubject();
        subject.forward(address(capabilities), abi.encodeCall(CapabilityRegistry.declare, (ECDSA)));

        // Kill the code: the subject stays a Contract in the registry.
        vm.etch(address(subject), "");

        assertEq(
            uint8(capabilities.subjectKind(address(subject))),
            uint8(CapabilityRegistry.SubjectKind.Contract)
        );
    }

    // -------------------------------------------------------------- revoking

    function test_revoke_removesNonActiveDeclaration() public {
        vm.startPrank(ALICE);
        capabilities.declare(ECDSA);
        capabilities.declare(MLDSA);

        vm.expectEmit(true, true, false, true, address(capabilities));
        emit CapabilityRegistry.CapabilityRevoked(ALICE, MLDSA);
        capabilities.revoke(MLDSA);
        vm.stopPrank();

        assertFalse(capabilities.hasDeclared(ALICE, MLDSA));
        assertEq(capabilities.declarationCount(ALICE), 1);
        assertTrue(capabilities.hasDeclared(ALICE, ECDSA));
    }

    function test_revoke_activeSchemeIsBlocked() public {
        vm.startPrank(ALICE);
        capabilities.declare(ECDSA);

        vm.expectRevert(
            abi.encodeWithSelector(CapabilityRegistry.CannotRevokeActiveScheme.selector, ECDSA)
        );
        capabilities.revoke(ECDSA);
        vm.stopPrank();

        assertTrue(capabilities.hasDeclared(ALICE, ECDSA));
        assertEq(capabilities.activeSchemeOf(ALICE), ECDSA);
    }

    function test_revoke_undeclaredReverts() public {
        vm.startPrank(ALICE);
        capabilities.declare(ECDSA);

        vm.expectRevert(
            abi.encodeWithSelector(
                CapabilityRegistry.SchemeNotDeclared.selector, ALICE, MLDSA
            )
        );
        capabilities.revoke(MLDSA);
        vm.stopPrank();
    }

    // ------------------------------------------------------ capability updates

    function test_setActiveScheme_upgradeAllowedAndBumpsVersion() public {
        vm.startPrank(ALICE);
        capabilities.declare(ECDSA);
        capabilities.declare(MLDSA);

        vm.expectEmit(true, true, true, true, address(capabilities));
        emit CapabilityRegistry.ActiveSchemeChanged(ALICE, ECDSA, MLDSA, 2);
        capabilities.setActiveScheme(MLDSA);
        vm.stopPrank();

        assertEq(capabilities.activeSchemeOf(ALICE), MLDSA);
        assertEq(capabilities.keyVersionOf(ALICE), 2);
    }

    function test_setActiveScheme_equalLevelAllowed() public {
        schemeRegistry.registerScheme(keccak256("TWIN"), "Twin of ML-DSA", 80);

        vm.startPrank(ALICE);
        capabilities.declare(MLDSA);
        capabilities.declare(keccak256("TWIN"));
        capabilities.setActiveScheme(keccak256("TWIN"));
        vm.stopPrank();

        assertEq(capabilities.activeSchemeOf(ALICE), keccak256("TWIN"));
    }

    function test_setActiveScheme_downgradeRequiresMigration() public {
        vm.startPrank(ALICE);
        capabilities.declare(ECDSA);
        capabilities.declare(MLDSA);
        capabilities.setActiveScheme(MLDSA);

        vm.expectRevert(
            abi.encodeWithSelector(
                CapabilityRegistry.DowngradeRequiresMigration.selector, MLDSA, ECDSA
            )
        );
        capabilities.setActiveScheme(ECDSA);
        vm.stopPrank();

        assertEq(capabilities.activeSchemeOf(ALICE), MLDSA, "downgrade blocked");
        assertEq(capabilities.keyVersionOf(ALICE), 2, "key version unchanged");
    }

    function test_setActiveScheme_requiresDeclaration() public {
        vm.startPrank(ALICE);
        capabilities.declare(ECDSA);

        vm.expectRevert(
            abi.encodeWithSelector(CapabilityRegistry.SchemeNotDeclared.selector, ALICE, MLDSA)
        );
        capabilities.setActiveScheme(MLDSA);
        vm.stopPrank();
    }

    function test_setActiveScheme_requiresActiveScheme() public {
        vm.startPrank(ALICE);
        capabilities.declare(ECDSA);
        capabilities.declare(MLDSA);
        vm.stopPrank();

        // Declared while active, then deactivated by the operator.
        schemeRegistry.setSchemeActive(MLDSA, false);

        vm.prank(ALICE);
        vm.expectRevert(
            abi.encodeWithSelector(CapabilityRegistry.SchemeNotAvailable.selector, MLDSA)
        );
        capabilities.setActiveScheme(MLDSA);
    }

    function test_declare_boundedSet() public {
        uint256 max = capabilities.MAX_SCHEMES_PER_SUBJECT();
        for (uint256 i = 0; i < max - 1; i++) {
            schemeRegistry.registerScheme(keccak256(abi.encode("extra", i)), "extra", 10 + uint8(i));
        }

        for (uint256 i = 0; i < max - 1; i++) {
            vm.prank(ALICE);
            capabilities.declare(keccak256(abi.encode("extra", i)));
        }
        vm.prank(ALICE);
        capabilities.declare(ECDSA);

        assertEq(capabilities.declarationCount(ALICE), max);

        vm.prank(ALICE);
        vm.expectRevert(abi.encodeWithSelector(CapabilityRegistry.TooManySchemes.selector, max));
        capabilities.declare(MLDSA);

        assertEq(capabilities.declarationCount(ALICE), max, "set did not grow");
    }

    function test_canAddScheme() public view {
        assertTrue(capabilities.canAddScheme(ALICE, ECDSA));
    }

    // ------------------------------------------------------------- registrar

    function test_declareFor_registrarOnly() public {
        capabilities.setRegistrar(address(this), true);

        capabilities.declareFor(ALICE, MLDSA);
        assertTrue(capabilities.hasDeclared(ALICE, MLDSA));
        assertEq(capabilities.declarationOf(ALICE, MLDSA).declaredBy, address(this));

        vm.prank(BOB);
        vm.expectRevert(
            abi.encodeWithSelector(CapabilityRegistry.NotRegistrar.selector, BOB)
        );
        capabilities.declareFor(BOB, MLDSA);
    }

    function test_registrar_cannotRotateOrMigrate() public {
        capabilities.setRegistrar(address(this), true);
        capabilities.declareFor(ALICE, ECDSA);

        vm.expectRevert();
        capabilities.applyMigration(ALICE, ECDSA, MLDSA, 1, 1);
    }

    // ----------------------------------------------------------- attestation

    function test_attestation_attestorOnly() public {
        address attestor = address(0xA77E5);
        capabilities.setAttestor(attestor, true);

        vm.prank(ALICE);
        capabilities.declare(MLDSA);

        vm.prank(attestor);
        capabilities.setVerification(ALICE, MLDSA, true);

        assertEq(
            uint8(capabilities.declarationOf(ALICE, MLDSA).verification),
            uint8(CapabilityRegistry.VerificationStatus.Attested)
        );
        assertEq(capabilities.declarationOf(ALICE, MLDSA).attestedBy, attestor);

        vm.prank(BOB);
        vm.expectRevert(abi.encodeWithSelector(CapabilityRegistry.NotAttestor.selector, BOB));
        capabilities.setVerification(ALICE, MLDSA, true);
    }

    function test_attestation_cannotAttestUndeclared() public {
        address attestor = address(0xA77E5);
        capabilities.setAttestor(attestor, true);

        vm.prank(attestor);
        vm.expectRevert(
            abi.encodeWithSelector(CapabilityRegistry.SchemeNotDeclared.selector, ALICE, MLDSA)
        );
        capabilities.setVerification(ALICE, MLDSA, true);
    }

    // ------------------------------------------------------------ views/fuzz

    function test_capabilitiesOf_reportsLiveLevels() public {
        vm.startPrank(ALICE);
        capabilities.declare(ECDSA);
        capabilities.declare(MLDSA);
        vm.stopPrank();

        (bytes32[] memory ids, uint8[] memory levels,) = capabilities.capabilitiesOf(ALICE);
        assertEq(ids.length, 2);
        assertEq(levels[0], 20);
        assertEq(levels[1], 80);

        schemeRegistry.updateScheme(MLDSA, "ML-DSA-65", 85);
        (, levels,) = capabilities.capabilitiesOf(ALICE);
        assertEq(levels[1], 85, "re-ranking applies immediately");
    }

    function test_compatibility_betweenSubjects() public {
        vm.startPrank(ALICE);
        capabilities.declare(ECDSA);
        capabilities.declare(MLDSA);
        vm.stopPrank();

        vm.startPrank(BOB);
        capabilities.declare(MLDSA);
        capabilities.declare(ED25519);
        vm.stopPrank();

        (bool ok, bytes32[] memory shared, uint8[] memory levels) =
            capabilities.compatibility(ALICE, BOB);

        assertTrue(ok);
        assertEq(shared.length, 1);
        assertEq(shared[0], MLDSA);
        assertEq(levels[0], 80);
    }

    function test_compatibility_noOverlap() public {
        vm.prank(ALICE);
        capabilities.declare(ECDSA);
        vm.prank(BOB);
        capabilities.declare(MLDSA);

        (bool ok, bytes32[] memory shared,) = capabilities.compatibility(ALICE, BOB);
        assertFalse(ok);
        assertEq(shared.length, 0);
    }

    function test_listSubjects_pages() public {
        vm.prank(ALICE);
        capabilities.declare(ECDSA);
        vm.prank(BOB);
        capabilities.declare(ECDSA);

        (address[] memory subjects, CapabilityRegistry.SubjectKind[] memory kinds) =
            capabilities.listSubjects(1, 10);

        assertEq(subjects.length, 1);
        assertEq(subjects[0], BOB);
        assertEq(uint8(kinds[0]), uint8(CapabilityRegistry.SubjectKind.Account));

        (address[] memory none,) = capabilities.listSubjects(5, 10);
        assertEq(none.length, 0);
    }

    function test_setMigrationManager_setOnce() public {
        vm.expectRevert(
            abi.encodeWithSelector(
                CapabilityRegistry.MigrationManagerAlreadySet.selector, address(manager)
            )
        );
        capabilities.setMigrationManager(address(0x1234));

        assertEq(capabilities.migrationManager(), address(manager));
    }

    function test_applyMigration_onlyManager() public {
        vm.prank(ALICE);
        capabilities.declare(ECDSA);

        vm.prank(ALICE);
        vm.expectRevert(
            abi.encodeWithSelector(CapabilityRegistry.OnlyMigrationManager.selector, ALICE)
        );
        capabilities.applyMigration(ALICE, ECDSA, MLDSA, 1, 1);

        // Not even the owner (who deployed the stack) can move a key version.
        vm.expectRevert(
            abi.encodeWithSelector(
                CapabilityRegistry.OnlyMigrationManager.selector, address(this)
            )
        );
        capabilities.applyMigration(ALICE, ECDSA, MLDSA, 1, 1);

        assertEq(capabilities.activeSchemeOf(ALICE), ECDSA);
    }

    function testFuzz_declare_rejectsUnregisteredScheme(bytes32 schemeId) public {
        vm.assume(!schemeRegistry.isRegistered(schemeId));

        vm.prank(ALICE);
        vm.expectRevert(
            abi.encodeWithSelector(CapabilityRegistry.SchemeNotAvailable.selector, schemeId)
        );
        capabilities.declare(schemeId);

        assertFalse(capabilities.isRegisteredSubject(ALICE));
    }

    // ------------------------------------------------------------- internals

    function _info(address subject)
        internal
        view
        returns (
            CapabilityRegistry.SubjectKind kind,
            bytes32 active,
            uint32 keyVersion,
            bool registered
        )
    {
        (kind, active, keyVersion, registered,) = capabilities.subjectInfo(subject);
    }
}

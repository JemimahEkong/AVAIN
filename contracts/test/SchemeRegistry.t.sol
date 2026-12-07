// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";

import {ActivityLog} from "../src/ActivityLog.sol";
import {SchemeRegistry} from "../src/SchemeRegistry.sol";

contract SchemeRegistryTest is Test {
    event SchemeRegistered(bytes32 indexed id, string name, uint8 level);
    event SchemeUpdated(bytes32 indexed id, string name, uint8 level);
    event SchemeStatusChanged(bytes32 indexed id, bool active);

    ActivityLog internal auditLog;
    SchemeRegistry internal registry;

    address internal constant ALICE = address(0xA11CE);

    bytes32 internal constant ECDSA = keccak256("ECDSA_SECP256K1");
    bytes32 internal constant MLDSA = keccak256("ML_DSA_65");

    function setUp() public {
        auditLog = new ActivityLog(address(this));
        registry = new SchemeRegistry(address(this), auditLog);
        auditLog.setWriter(address(registry), true);
    }

    // ----------------------------------------------------------- registration

    function test_registerScheme_storesMetadata() public {
        vm.expectEmit(true, false, false, true, address(registry));
        emit SchemeRegistered(MLDSA, "ML-DSA-65", 80);

        registry.registerScheme(MLDSA, "ML-DSA-65", 80);

        SchemeRegistry.Scheme memory scheme = registry.getScheme(MLDSA);
        assertEq(scheme.name, "ML-DSA-65");
        assertEq(scheme.level, 80);
        assertTrue(scheme.active);
        assertEq(scheme.registeredAt, block.timestamp);

        assertTrue(registry.isRegistered(MLDSA));
        assertTrue(registry.isActive(MLDSA));
        assertEq(registry.levelOf(MLDSA), 80);
        assertEq(registry.nameOf(MLDSA), "ML-DSA-65");
        assertEq(registry.schemeCount(), 1);
    }

    function test_registerScheme_rejectsDuplicate() public {
        registry.registerScheme(MLDSA, "ML-DSA-65", 80);

        vm.expectRevert(
            abi.encodeWithSelector(SchemeRegistry.SchemeAlreadyRegistered.selector, MLDSA)
        );
        registry.registerScheme(MLDSA, "ML-DSA-65 (again)", 81);

        assertEq(registry.schemeCount(), 1, "no duplicate entry");
        assertEq(registry.levelOf(MLDSA), 80, "level unchanged");
    }

    function test_registerScheme_rejectsZeroIdentifier() public {
        vm.expectRevert(SchemeRegistry.ZeroSchemeId.selector);
        registry.registerScheme(bytes32(0), "zero", 10);
    }

    function test_registerScheme_rejectsEmptyName() public {
        vm.expectRevert(SchemeRegistry.EmptySchemeName.selector);
        registry.registerScheme(MLDSA, "", 80);
    }

    function test_registerScheme_rejectsLongName() public {
        string memory name = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"; // 67
        vm.expectRevert(abi.encodeWithSelector(SchemeRegistry.SchemeNameTooLong.selector, 67));
        registry.registerScheme(MLDSA, name, 80);
    }

    function test_registerScheme_rejectsLevelZero() public {
        vm.expectRevert(abi.encodeWithSelector(SchemeRegistry.InvalidLevel.selector, 0));
        registry.registerScheme(MLDSA, "ML-DSA-65", 0);
    }

    function test_registerScheme_rejectsLevelAboveMax() public {
        vm.expectRevert(abi.encodeWithSelector(SchemeRegistry.InvalidLevel.selector, 101));
        registry.registerScheme(MLDSA, "ML-DSA-65", 101);
    }

    function test_registerScheme_onlyOwner() public {
        vm.prank(ALICE);
        vm.expectRevert();
        registry.registerScheme(MLDSA, "ML-DSA-65", 80);

        assertFalse(registry.isRegistered(MLDSA));
    }

    function test_registerScheme_boundedCatalogue() public {
        uint256 max = registry.MAX_SCHEMES();
        for (uint256 i = 0; i < max; i++) {
            registry.registerScheme(keccak256(abi.encode(i)), "scheme", 10);
        }

        vm.expectRevert(abi.encodeWithSelector(SchemeRegistry.TooManySchemes.selector, max));
        registry.registerScheme(keccak256("overflow"), "scheme", 10);
    }

    // --------------------------------------------------------------- updates

    function test_updateScheme_changesLevelAndName() public {
        registry.registerScheme(MLDSA, "ML-DSA-65", 80);

        vm.expectEmit(true, false, false, true, address(registry));
        emit SchemeUpdated(MLDSA, "ML-DSA-65 (2024)", 85);
        registry.updateScheme(MLDSA, "ML-DSA-65 (2024)", 85);

        assertEq(registry.levelOf(MLDSA), 85);
        assertEq(registry.nameOf(MLDSA), "ML-DSA-65 (2024)");
    }

    function test_updateScheme_rejectsUnknownScheme() public {
        vm.expectRevert(
            abi.encodeWithSelector(SchemeRegistry.SchemeNotRegistered.selector, MLDSA)
        );
        registry.updateScheme(MLDSA, "ML-DSA-65", 80);
    }

    function test_updateScheme_onlyOwner() public {
        registry.registerScheme(MLDSA, "ML-DSA-65", 80);

        vm.prank(ALICE);
        vm.expectRevert();
        registry.updateScheme(MLDSA, "hijacked", 1);

        assertEq(registry.levelOf(MLDSA), 80);
    }

    function test_setSchemeActive_togglesAndKeepsDeclaration() public {
        registry.registerScheme(MLDSA, "ML-DSA-65", 80);

        vm.expectEmit(true, false, false, true, address(registry));
        emit SchemeStatusChanged(MLDSA, false);
        registry.setSchemeActive(MLDSA, false);

        assertFalse(registry.isActive(MLDSA));
        assertTrue(registry.isRegistered(MLDSA), "deactivation is not deletion");
        assertEq(registry.levelOf(MLDSA), 80);
    }

    function test_setSchemeActive_rejectsUnknownScheme() public {
        vm.expectRevert(
            abi.encodeWithSelector(SchemeRegistry.SchemeNotRegistered.selector, MLDSA)
        );
        registry.setSchemeActive(MLDSA, true);
    }

    function test_setSchemeActive_onlyOwner() public {
        registry.registerScheme(MLDSA, "ML-DSA-65", 80);

        vm.prank(ALICE);
        vm.expectRevert();
        registry.setSchemeActive(MLDSA, false);

        assertTrue(registry.isActive(MLDSA));
    }

    // --------------------------------------------------------------- paging

    function test_listSchemes_pages() public {
        registry.registerScheme(ECDSA, "ECDSA", 20);
        registry.registerScheme(MLDSA, "ML-DSA-65", 80);

        (bytes32[] memory ids, string[] memory names, uint8[] memory levels, bool[] memory actives) =
            registry.listSchemes(1, 10);

        assertEq(ids.length, 1);
        assertEq(ids[0], MLDSA);
        assertEq(names[0], "ML-DSA-65");
        assertEq(levels[0], 80);
        assertTrue(actives[0]);
    }

    function test_listSchemes_clampsLimit() public {
        registry.registerScheme(ECDSA, "ECDSA", 20);
        registry.registerScheme(MLDSA, "ML-DSA-65", 80);

        (bytes32[] memory ids,,,) = registry.listSchemes(0, 1);
        assertEq(ids.length, 1);
        assertEq(ids[0], ECDSA);
    }

    function test_listSchemes_beyondEndIsEmpty() public {
        registry.registerScheme(ECDSA, "ECDSA", 20);

        (bytes32[] memory ids,,,) = registry.listSchemes(5, 10);
        assertEq(ids.length, 0);

        (bytes32[] memory zeroLimit,,,) = registry.listSchemes(0, 0);
        assertEq(zeroLimit.length, 0);
    }

    // ------------------------------------------------------------------ auditLog

    function test_registrationIsRecordedInActivityLog() public {
        registry.registerScheme(MLDSA, "ML-DSA-65", 80);

        ActivityLog.Entry[] memory entries = auditLog.recent(1);
        assertEq(entries.length, 1);
        assertEq(entries[0].kind, uint8(ActivityLog.Kind.SchemeRegistered));
        assertEq(entries[0].a, MLDSA);
        assertEq(uint256(entries[0].b), 80);
        assertEq(entries[0].subject, address(0));
    }

    // ----------------------------------------------------------------- fuzz

    function testFuzz_registerScheme(bytes32 id, uint8 level) public {
        level = uint8(bound(level, 1, 100));
        vm.assume(id != bytes32(0));

        registry.registerScheme(id, "fuzz", level);

        assertTrue(registry.isRegistered(id));
        assertEq(registry.levelOf(id), level);
    }

    function testFuzz_registerScheme_rejectsOutOfRangeLevel(uint8 level) public {
        vm.assume(level == 0 || level > 100);

        vm.expectRevert(abi.encodeWithSelector(SchemeRegistry.InvalidLevel.selector, level));
        registry.registerScheme(MLDSA, "fuzz", level);
    }
}

// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";

import {CompatibilityLib} from "../src/libraries/CompatibilityLib.sol";

/// @notice Thin external wrapper so the pure library can be fuzzed through the ABI.
contract CompatibilityHarness {
    function shared(bytes32[] calldata a, uint8[] calldata la, bytes32[] calldata b, uint8[] calldata lb)
        external
        pure
        returns (bytes32[] memory ids, uint8[] memory levels)
    {
        return CompatibilityLib.shared(
            CompatibilityLib.Set({ids: a, levels: la}), CompatibilityLib.Set({ids: b, levels: lb})
        );
    }

    function compatible(bytes32[] calldata a, bytes32[] calldata b) external pure returns (bool) {
        return CompatibilityLib.compatible(
            CompatibilityLib.Set({ids: a, levels: new uint8[](a.length)}),
            CompatibilityLib.Set({ids: b, levels: new uint8[](b.length)})
        );
    }

    function strongest(bytes32[] calldata ids, uint8[] calldata levels)
        external
        pure
        returns (bytes32 id, uint8 level)
    {
        return CompatibilityLib.strongest(CompatibilityLib.Set({ids: ids, levels: levels}));
    }

    function meetsStrength(uint8 have, uint8 required) external pure returns (bool) {
        return CompatibilityLib.meetsStrength(have, required);
    }
}

contract CompatibilityTest is Test {
    CompatibilityHarness internal harness;

    bytes32 internal constant A = keccak256("A");
    bytes32 internal constant B = keccak256("B");
    bytes32 internal constant C = keccak256("C");
    bytes32 internal constant D = keccak256("D");

    function setUp() public {
        harness = new CompatibilityHarness();
    }

    function _ids(bytes32 a) internal pure returns (bytes32[] memory ids) {
        ids = new bytes32[](1);
        ids[0] = a;
    }

    function _ids(bytes32 a, bytes32 b) internal pure returns (bytes32[] memory ids) {
        ids = new bytes32[](2);
        ids[0] = a;
        ids[1] = b;
    }

    function _ids(bytes32 a, bytes32 b, bytes32 c) internal pure returns (bytes32[] memory ids) {
        ids = new bytes32[](3);
        ids[0] = a;
        ids[1] = b;
        ids[2] = c;
    }

    function _levels(uint8 a) internal pure returns (uint8[] memory levels) {
        levels = new uint8[](1);
        levels[0] = a;
    }

    function _levels(uint8 a, uint8 b, uint8 c) internal pure returns (uint8[] memory levels) {
        levels = new uint8[](3);
        levels[0] = a;
        levels[1] = b;
        levels[2] = c;
    }

    function _levels(uint8 a, uint8 b) internal pure returns (uint8[] memory levels) {
        levels = new uint8[](2);
        levels[0] = a;
        levels[1] = b;
    }

    // -------------------------------------------------------------- intersect

    function test_shared_returnsOverlapInAOrder() public view {
        (bytes32[] memory ids, uint8[] memory levels) =
            harness.shared(_ids(A, B, C), _levels(10, 20, 30), _ids(C, A), _levels(30, 11));

        assertEq(ids.length, 2);
        assertEq(ids[0], A, "kept a's order");
        assertEq(ids[1], C);
        assertEq(levels[0], 10);
        assertEq(levels[1], 30);
    }

    function test_shared_emptyWhenDisjoint() public view {
        (bytes32[] memory ids,) = harness.shared(_ids(A), _levels(10), _ids(B), _levels(20));
        assertEq(ids.length, 0);
        assertFalse(harness.compatible(_ids(A), _ids(B)));
    }

    function test_shared_emptySets() public view {
        bytes32[] memory empty = new bytes32[](0);
        uint8[] memory emptyLevels = new uint8[](0);

        (bytes32[] memory ids,) = harness.shared(empty, emptyLevels, _ids(A), _levels(10));
        assertEq(ids.length, 0);
        assertFalse(harness.compatible(empty, _ids(A)));
    }

    function test_shared_deduplicates() public view {
        (bytes32[] memory ids,) =
            harness.shared(_ids(A, A, A), _levels(10, 10, 10), _ids(A), _levels(10));

        assertEq(ids.length, 1, "duplicates collapse to one");
        assertEq(ids[0], A);
    }

    function test_shared_ignoresZeroIdentifier() public view {
        (bytes32[] memory ids,) = harness.shared(
            _ids(bytes32(0), A), _levels(0, 10), _ids(bytes32(0), A), _levels(0, 10)
        );
        assertEq(ids.length, 1);
        assertEq(ids[0], A);
    }

    function test_compatible_trueOnOverlap() public view {
        assertTrue(harness.compatible(_ids(A, B), _ids(D, B)));
    }

    // --------------------------------------------------------------- strength

    function test_strongest_picksHighestLevel() public view {
        (bytes32 id, uint8 level) = harness.strongest(_ids(A, B, C), _levels(20, 80, 50));
        assertEq(id, B);
        assertEq(level, 80);
    }

    function test_strongest_tiesResolveToFirst() public view {
        (bytes32 id,) = harness.strongest(_ids(A, B), _levels(50, 50));
        assertEq(id, A);
    }

    function test_strongest_emptySet() public view {
        bytes32[] memory empty = new bytes32[](0);
        (bytes32 id, uint8 level) = harness.strongest(empty, new uint8[](0));
        assertEq(id, bytes32(0));
        assertEq(level, 0);
    }

    function test_meetsStrength() public view {
        assertTrue(harness.meetsStrength(80, 80));
        assertTrue(harness.meetsStrength(90, 80));
        assertFalse(harness.meetsStrength(20, 80));
        assertTrue(harness.meetsStrength(0, 0), "no requirement is always met");
        assertFalse(harness.meetsStrength(0, 1));
    }

    // ------------------------------------------------------------------ fuzz

    function testFuzz_shared_isSubsetOfBoth(bytes32[4] calldata aIds, bytes32[4] calldata bIds) public view {
        bytes32[] memory a = new bytes32[](4);
        bytes32[] memory b = new bytes32[](4);
        for (uint256 i = 0; i < 4; i++) {
            a[i] = aIds[i];
            b[i] = bIds[i];
        }

        (bytes32[] memory ids,) = harness.shared(a, new uint8[](4), b, new uint8[](4));

        for (uint256 i = 0; i < ids.length; i++) {
            bool inA;
            bool inB;
            for (uint256 j = 0; j < 4; j++) {
                if (a[j] == ids[i]) inA = true;
                if (b[j] == ids[i]) inB = true;
            }
            assertTrue(inA && inB, "every shared scheme is on both sides");
        }

        assertLe(ids.length, 4, "bounded by the smaller input");
    }

    function testFuzz_compatible_matchesSharedLength(bytes32[3] calldata aIds, bytes32[3] calldata bIds)
        public
        view
    {
        bytes32[] memory a = new bytes32[](3);
        bytes32[] memory b = new bytes32[](3);
        for (uint256 i = 0; i < 3; i++) {
            a[i] = aIds[i];
            b[i] = bIds[i];
        }

        (bytes32[] memory ids,) = harness.shared(a, new uint8[](3), b, new uint8[](3));
        assertEq(harness.compatible(a, b), ids.length != 0);
    }
}

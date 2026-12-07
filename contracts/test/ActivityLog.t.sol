// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";

import {ActivityLog} from "../src/ActivityLog.sol";

contract ActivityLogTest is Test {
    ActivityLog internal auditLog;

    address internal constant WRITER = address(0x1111);
    address internal constant STRANGER = address(0xBAD);
    address internal constant SUBJECT = address(0x5555);

    function setUp() public {
        auditLog = new ActivityLog(address(this));
        auditLog.setWriter(WRITER, true);
    }

    // ------------------------------------------------------------------ access

    function test_record_onlyWriter() public {
        vm.prank(STRANGER);
        vm.expectRevert(abi.encodeWithSelector(ActivityLog.NotWriter.selector, STRANGER));
        auditLog.record(ActivityLog.Kind.CapabilityDeclared, SUBJECT, bytes32("a"), bytes32("b"), 0);
    }

    function test_setWriter_onlyOwner() public {
        vm.prank(STRANGER);
        vm.expectRevert();
        auditLog.setWriter(STRANGER, true);

        assertFalse(auditLog.isWriter(STRANGER));
    }

    function test_setWriter_canRevoke() public {
        auditLog.setWriter(WRITER, false);
        assertFalse(auditLog.isWriter(WRITER));

        vm.prank(WRITER);
        vm.expectRevert(abi.encodeWithSelector(ActivityLog.NotWriter.selector, WRITER));
        auditLog.record(ActivityLog.Kind.CapabilityDeclared, SUBJECT, 0, 0, 0);
    }

    // ------------------------------------------------------------------ write

    function test_record_storesEntry() public {
        vm.warp(1_700_000_000);

        vm.prank(WRITER);
        uint256 seq = auditLog.record(ActivityLog.Kind.MigrationExecuted, SUBJECT, bytes32("ecdsa"), bytes32("mldsa"), 7);

        assertEq(seq, 1);
        assertEq(auditLog.total(), 1);
        assertEq(auditLog.size(), 1);
        assertEq(auditLog.windowStart(), 1);

        ActivityLog.Entry memory entry = auditLog.at(1);
        assertEq(entry.kind, uint8(ActivityLog.Kind.MigrationExecuted));
        assertEq(entry.subject, SUBJECT);
        assertEq(entry.a, bytes32("ecdsa"));
        assertEq(entry.b, bytes32("mldsa"));
        assertEq(entry.ref, 7);
        assertEq(entry.timestamp, 1_700_000_000);
    }

    function test_recent_returnsNewestFirst() public {
        for (uint256 i = 1; i <= 3; i++) {
            vm.prank(WRITER);
            auditLog.record(ActivityLog.Kind.CapabilityDeclared, SUBJECT, bytes32(i), 0, i);
        }

        ActivityLog.Entry[] memory entries = auditLog.recent(2);
        assertEq(entries.length, 2);
        assertEq(entries[0].ref, 3, "newest first");
        assertEq(entries[1].ref, 2);
    }

    function test_recent_clampsToAvailable() public {
        vm.prank(WRITER);
        auditLog.record(ActivityLog.Kind.CapabilityDeclared, SUBJECT, 0, 0, 0);

        assertEq(auditLog.recent(10).length, 1);
        assertEq(auditLog.recent(0).length, 0);
    }

    function test_recent_emptyLog() public view {
        assertEq(auditLog.recent(5).length, 0);
        assertEq(auditLog.size(), 0);
        assertEq(auditLog.windowStart(), 1);
    }

    function test_at_rejectsUnknownSequence() public {
        vm.expectRevert(abi.encodeWithSelector(ActivityLog.SeqOutOfRange.selector, 1));
        auditLog.at(1);

        vm.expectRevert(abi.encodeWithSelector(ActivityLog.SeqOutOfRange.selector, 0));
        auditLog.at(0);
    }

    // ------------------------------------------------------------- ring buffer

    function test_ring_wrapsAndBoundsStorage() public {
        uint256 capacity = auditLog.CAPACITY();
        uint256 writes = capacity + 44;

        for (uint256 i = 1; i <= writes; i++) {
            vm.prank(WRITER);
            auditLog.record(ActivityLog.Kind.CapabilityDeclared, SUBJECT, 0, 0, i);
        }

        assertEq(auditLog.total(), writes, "sequence keeps counting");
        assertEq(auditLog.size(), capacity, "buffer stays bounded");
        assertEq(auditLog.windowStart(), writes - capacity + 1, "oldest readable sequence");

        ActivityLog.Entry[] memory entries = auditLog.recent(capacity);
        assertEq(entries.length, capacity);
        assertEq(entries[0].ref, writes, "newest entry");
        assertEq(entries[capacity - 1].ref, writes - capacity + 1, "oldest surviving entry");

        // Overwritten entries are gone, and say so instead of returning zeros.
        assertFalse(auditLog.has(writes - capacity));
        vm.expectRevert(
            abi.encodeWithSelector(ActivityLog.EntryOverwritten.selector, writes - capacity)
        );
        auditLog.at(writes - capacity);

        assertTrue(auditLog.has(writes - capacity + 1));
        assertEq(auditLog.at(writes - capacity + 1).ref, writes - capacity + 1);
    }

    function test_ring_writesConstantNumberOfSlots() public {
        uint256 capacity = auditLog.CAPACITY();

        for (uint256 i = 1; i <= capacity; i++) {
            vm.prank(WRITER);
            auditLog.record(ActivityLog.Kind.CapabilityDeclared, SUBJECT, 0, 0, i);
        }

        uint256 gasBefore = gasleft();
        vm.prank(WRITER);
        auditLog.record(ActivityLog.Kind.CapabilityDeclared, SUBJECT, 0, bytes32(uint256(1)), capacity + 1);
        uint256 firstWrapGas = gasBefore - gasleft();

        gasBefore = gasleft();
        vm.prank(WRITER);
        auditLog.record(ActivityLog.Kind.CapabilityDeclared, SUBJECT, 0, bytes32(uint256(1)), capacity + 2);
        uint256 secondWrapGas = gasBefore - gasleft();

        assertEq(auditLog.size(), capacity);
        assertApproxEqAbs(firstWrapGas, secondWrapGas, 2_000, "O(1) writes");
        assertLt(firstWrapGas, 120_000, "bounded write cost");
    }

    // ------------------------------------------------------------------- fuzz

    function testFuzz_recent_newestFirst(uint16 requested) public {
        requested = uint16(bound(requested, 1, 300));

        for (uint256 i = 1; i <= requested; i++) {
            vm.prank(WRITER);
            auditLog.record(ActivityLog.Kind.CapabilityDeclared, SUBJECT, 0, 0, i);
        }

        uint256 available = requested < auditLog.CAPACITY() ? requested : auditLog.CAPACITY();
        ActivityLog.Entry[] memory entries = auditLog.recent(available);
        assertEq(entries.length, available);
        assertEq(entries[0].ref, requested);
    }
}

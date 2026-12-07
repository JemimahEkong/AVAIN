// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";

/// @title ActivityLog
/// @notice Bounded on-chain history for AVAIN registrations and migrations.
///
/// Why this exists: the public X Layer RPC rejects `eth_getLogs` over more than
/// 100 blocks ("block range greater than 100 max"), so the Activity page cannot
/// be a log scanner. Events are still emitted for real indexers; this contract
/// is what the dApp reads.
///
/// Design: a fixed 256-slot ring buffer. Writes are O(1) and never grow storage,
/// so `record` costs the same on entry 1 and entry 1,000,000. Reads are bounded
/// by `CAPACITY`. Once the buffer wraps, the oldest entries are overwritten —
/// the sequence number (`seq`) makes the gap explicit instead of silently
/// presenting a truncated history as complete.
contract ActivityLog is Ownable2Step {
    /// @notice Ring size. Enough for a demo and for a long tail of recent use.
    uint256 public constant CAPACITY = 256;

    enum Kind {
        SchemeRegistered,
        SchemeUpdated,
        SchemeStatusChanged,
        CapabilityDeclared,
        CapabilityRevoked,
        ActiveSchemeChanged,
        MigrationRequested,
        MigrationDenied,
        MigrationExecuted,
        MigrationCancelled
    }

    struct Entry {
        uint64 timestamp;
        uint8 kind;
        address subject;
        bytes32 a;
        bytes32 b;
        uint256 ref;
    }

    /// @dev slot 0 packs timestamp + kind + subject into one word.
    Entry[CAPACITY] private _ring;
    /// @dev Monotonic count of records ever written; `seq` is 1-based.
    uint256 private _total;
    /// @dev Next slot to overwrite: `_total % CAPACITY`.
    mapping(address => bool) private _writers;

    event WriterSet(address indexed writer, bool allowed);
    event Recorded(
        uint256 indexed seq, Kind kind, address indexed subject, bytes32 a, bytes32 b, uint256 ref
    );

    error NotWriter(address caller);
    error ZeroAddress();
    error SeqOutOfRange(uint256 seq);
    error EntryOverwritten(uint256 seq);

    modifier onlyWriter() {
        if (!_writers[msg.sender]) revert NotWriter(msg.sender);
        _;
    }

    constructor(address initialOwner) Ownable(initialOwner) {}

    // ------------------------------------------------------------------ admin

    function setWriter(address writer, bool allowed) external onlyOwner {
        if (writer == address(0)) revert ZeroAddress();
        _writers[writer] = allowed;
        emit WriterSet(writer, allowed);
    }

    function isWriter(address candidate) external view returns (bool) {
        return _writers[candidate];
    }

    // ------------------------------------------------------------------ write

    /// @notice Append one entry, overwriting the oldest slot once full.
    /// @return seq 1-based sequence number of the new entry.
    function record(Kind kind, address subject, bytes32 a, bytes32 b, uint256 ref)
        external
        onlyWriter
        returns (uint256 seq)
    {
        seq = _total + 1;
        uint256 slot = _total % CAPACITY;

        _ring[slot] = Entry({
            timestamp: uint64(block.timestamp),
            kind: uint8(kind),
            subject: subject,
            a: a,
            b: b,
            ref: ref
        });
        _total = seq;

        emit Recorded(seq, kind, subject, a, b, ref);
    }

    // ------------------------------------------------------------------ reads

    /// @notice Total number of entries ever written (not the buffer size).
    function total() external view returns (uint256) {
        return _total;
    }

    /// @notice Number of entries currently readable.
    function size() public view returns (uint256) {
        return _total < CAPACITY ? _total : CAPACITY;
    }

    /// @notice Oldest sequence number still held by the buffer.
    function windowStart() external view returns (uint256) {
        return _total > CAPACITY ? (_total - CAPACITY) + 1 : 1;
    }

    /// @notice True when `seq` has not been overwritten.
    function has(uint256 seq) external view returns (bool) {
        return seq != 0 && seq <= _total && size() != 0 && seq >= (_total > CAPACITY ? (_total - CAPACITY) + 1 : 1);
    }

    /// @notice Newest `count` entries, newest first.
    /// @dev Clamped to `size()`; `count == 0` returns an empty array.
    function recent(uint256 count) external view returns (Entry[] memory out) {
        uint256 available = size();
        if (count > available) count = available;

        out = new Entry[](count);
        for (uint256 i = 0; i < count; i++) {
            out[i] = _ring[(_total - 1 - i) % CAPACITY];
        }
    }

    /// @notice One entry by 1-based sequence number.
    /// @dev Reverts if the entry has been overwritten, so a missing entry can
    ///      never be mistaken for a successful but empty record.
    function at(uint256 seq) external view returns (Entry memory) {
        if (seq == 0 || seq > _total) revert SeqOutOfRange(seq);
        if (seq < (_total > CAPACITY ? (_total - CAPACITY) + 1 : 1)) revert EntryOverwritten(seq);
        return _ring[(seq - 1) % CAPACITY];
    }
}

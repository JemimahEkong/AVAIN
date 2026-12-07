// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

import {ActivityLog} from "./ActivityLog.sol";
import {CapabilityRegistry} from "./CapabilityRegistry.sol";
import {SchemeRegistry} from "./SchemeRegistry.sol";
import {TapeoutPolicyGate} from "./TapeoutPolicyGate.sol";

/// @title MigrationManager
/// @notice Requests, validates and finalises scheme migrations, with the final
///         authorisation decided by a real TapeOut circuit.
///
/// Lifecycle
///   1. `requestMigration` validates the request structurally, builds the six
///      policy bits from on-chain state, asks `TapeoutPolicyGate`, and stores the
///      request as `Pending` (allowed) or `Denied` (refused). A refusal does not
///      revert, so refusals are visible in history — but a `Denied` request can
///      never execute.
///   2. `executeMigration` recomputes the same six bits (state can change between
///      request and execution), asks the circuit again, and reverts with
///      `PolicyDenied` unless it still allows. Only then does it write.
///   3. `cancelMigration` lets the account abandon a pending request.
///
/// Trust boundaries
///   - The caller must be the account itself. There is no owner/operator
///     function that executes a migration, and no signature-based fast path, so
///     no privileged EOA can move anyone's key version.
///   - The owner configures policy (`setPairPolicy`) and scheme strength (in
///     `SchemeRegistry`). That changes *what the policy decides*, never the
///     ability to bypass the decision.
///   - Enforcement sits at the state-changing call, where it matters.
contract MigrationManager is Ownable2Step, ReentrancyGuard {
    enum Status {
        None,
        Pending,
        Executed,
        Cancelled,
        Denied,
        Superseded
    }

    struct Request {
        address account;
        bytes32 fromScheme;
        bytes32 toScheme;
        uint32 fromKeyVersion;
        uint64 requestedAt;
        uint64 expiresAt;
        Status status;
    }

    struct PairPolicy {
        bool permitted;
        bool downgradeAllowed;
    }

    /// @notice Default validity window for a request.
    uint64 public constant DEFAULT_TTL = 3 days;
    /// @notice Hard cap on a requested validity window.
    uint64 public constant MAX_TTL = 30 days;

    TapeoutPolicyGate public immutable gate;
    SchemeRegistry public immutable schemeRegistry;
    CapabilityRegistry public immutable capabilities;
    ActivityLog public immutable activityLog;

    mapping(uint256 => Request) private _requests;
    mapping(address => uint256) public openRequestOf;
    mapping(bytes32 => mapping(bytes32 => PairPolicy)) private _pairPolicy;

    /// @notice Number of requests ever created; also the newest request id.
    uint256 public requestCount;

    event PairPolicySet(bytes32 indexed from, bytes32 indexed to, bool permitted, bool downgradeAllowed);
    event MigrationRequested(
        uint256 indexed requestId,
        address indexed account,
        bytes32 indexed fromScheme,
        bytes32 toScheme,
        bytes1 inputs,
        bool allowed,
        uint64 expiresAt
    );
    event MigrationExecuted(
        uint256 indexed requestId,
        address indexed account,
        bytes32 indexed fromScheme,
        bytes32 toScheme,
        bytes1 inputs,
        uint32 keyVersion
    );
    event MigrationCancelled(uint256 indexed requestId, address indexed account);
    event MigrationSuperseded(uint256 indexed requestId, uint256 indexed byRequestId);

    error ZeroAddress();
    error AccountNotRegistered(address account);
    error SameScheme(bytes32 schemeId);
    error SchemeNotRegistered(bytes32 schemeId);
    error TooManyDeclarations(address account);
    error InvalidTtl(uint64 ttl);
    error RequestAlreadyPending(uint256 requestId);
    error UnknownRequest(uint256 requestId);
    error NotRequestOwner(uint256 requestId, address caller);
    error RequestNotPending(uint256 requestId, Status status);
    error PolicyDenied(uint256 requestId, bytes1 inputs);

    constructor(
        TapeoutPolicyGate gate_,
        SchemeRegistry schemeRegistry_,
        CapabilityRegistry capabilities_,
        ActivityLog activityLog_,
        address initialOwner
    ) Ownable(initialOwner) {
        if (
            address(gate_) == address(0) || address(schemeRegistry_) == address(0)
                || address(capabilities_) == address(0) || address(activityLog_) == address(0)
        ) revert ZeroAddress();

        gate = gate_;
        schemeRegistry = schemeRegistry_;
        capabilities = capabilities_;
        activityLog = activityLog_;
    }

    // ------------------------------------------------------------------ policy

    /// @notice Allow or forbid a scheme pair, and decide whether a downgrade on
    ///         that pair is authorised.
    /// @dev Both schemes must exist in the catalogue; either may be inactive.
    function setPairPolicy(bytes32 from, bytes32 to, bool permitted, bool downgradeAllowed)
        external
        onlyOwner
    {
        if (!schemeRegistry.isRegistered(from)) revert SchemeNotRegistered(from);
        if (!schemeRegistry.isRegistered(to)) revert SchemeNotRegistered(to);

        _pairPolicy[from][to] = PairPolicy({permitted: permitted, downgradeAllowed: downgradeAllowed});

        emit PairPolicySet(from, to, permitted, downgradeAllowed);
    }

    function pairPolicy(bytes32 from, bytes32 to) external view returns (PairPolicy memory) {
        return _pairPolicy[from][to];
    }

    // --------------------------------------------------------------- requests

    function requestMigration(bytes32 toScheme) external returns (uint256 requestId) {
        return _request(msg.sender, toScheme, DEFAULT_TTL);
    }

    function requestMigrationWithTtl(bytes32 toScheme, uint64 ttl)
        external
        returns (uint256 requestId)
    {
        return _request(msg.sender, toScheme, ttl);
    }

    function _request(address account, bytes32 toScheme, uint64 ttl) private returns (uint256 requestId) {
        if (ttl == 0 || ttl > MAX_TTL) revert InvalidTtl(ttl);
        if (!capabilities.isRegisteredSubject(account)) revert AccountNotRegistered(account);

        bytes32 fromScheme = capabilities.activeSchemeOf(account);
        if (fromScheme == bytes32(0)) revert AccountNotRegistered(account);
        if (fromScheme == toScheme) revert SameScheme(toScheme);
        if (!schemeRegistry.isRegistered(toScheme)) revert SchemeNotRegistered(toScheme);
        if (!capabilities.canAddScheme(account, toScheme)) revert TooManyDeclarations(account);

        // A still-valid open request blocks a second one; an expired one is
        // superseded so an abandoned request can never wedge the account.
        uint256 open = openRequestOf[account];
        if (open != 0) {
            Request storage previous = _requests[open];
            if (previous.status == Status.Pending && block.timestamp <= previous.expiresAt) {
                revert RequestAlreadyPending(open);
            }
            if (previous.status == Status.Pending) {
                previous.status = Status.Superseded;
                emit MigrationSuperseded(open, requestCount + 1);
            }
            openRequestOf[account] = 0;
        }

        uint32 keyVersion = capabilities.keyVersionOf(account);

        // Fresh request: stateValid is true by construction, the other five bits
        // come from the registries and the pair policy.
        bool[6] memory flags =
            _flags(account, fromScheme, toScheme, keyVersion, uint64(block.timestamp));
        flags[5] = true;
        bytes1 inputs = _pack(flags);

        // Fail closed: a revert inside TapeOut aborts this call.
        bool allowed = gate.evaluate(inputs);

        requestId = ++requestCount;
        uint64 expiresAt = uint64(block.timestamp) + ttl;
        _requests[requestId] = Request({
            account: account,
            fromScheme: fromScheme,
            toScheme: toScheme,
            fromKeyVersion: keyVersion,
            requestedAt: uint64(block.timestamp),
            expiresAt: expiresAt,
            status: allowed ? Status.Pending : Status.Denied
        });

        if (allowed) {
            openRequestOf[account] = requestId;
            activityLog.record(
                ActivityLog.Kind.MigrationRequested, account, fromScheme, toScheme, requestId
            );
        } else {
            activityLog.record(
                ActivityLog.Kind.MigrationDenied, account, fromScheme, toScheme, requestId
            );
        }

        emit MigrationRequested(requestId, account, fromScheme, toScheme, inputs, allowed, expiresAt);
    }

    /// @notice Finalise a pending migration. The circuit is consulted again.
    /// @dev Reverts if the policy now denies: a denial must not look like a
    ///      successful call, and no state may change.
    function executeMigration(uint256 requestId) external nonReentrant returns (uint32 keyVersion) {
        Request storage request = _requests[requestId];
        if (request.status == Status.None) revert UnknownRequest(requestId);
        if (request.account != msg.sender) revert NotRequestOwner(requestId, msg.sender);
        if (request.status != Status.Pending) revert RequestNotPending(requestId, request.status);

        address account = request.account;
        bytes32 fromScheme = request.fromScheme;
        bytes32 toScheme = request.toScheme;
        uint32 fromKeyVersion = request.fromKeyVersion;
        uint64 expiresAt = request.expiresAt;

        bool[6] memory flags = _flags(account, fromScheme, toScheme, fromKeyVersion, expiresAt);
        bytes1 inputs = _pack(flags);

        if (!gate.evaluate(inputs)) revert PolicyDenied(requestId, inputs);

        // ---- effects (before any external call) ----------------------------
        request.status = Status.Executed;
        openRequestOf[account] = 0;

        // ---- interactions ---------------------------------------------------
        keyVersion = capabilities.applyMigration(
            account, fromScheme, toScheme, fromKeyVersion, requestId
        );
        activityLog.record(
            ActivityLog.Kind.MigrationExecuted, account, fromScheme, toScheme, requestId
        );

        emit MigrationExecuted(requestId, account, fromScheme, toScheme, inputs, keyVersion);
    }

    /// @notice Abandon a pending request.
    function cancelMigration(uint256 requestId) external {
        Request storage request = _requests[requestId];
        if (request.status == Status.None) revert UnknownRequest(requestId);
        if (request.account != msg.sender) revert NotRequestOwner(requestId, msg.sender);
        if (request.status != Status.Pending) revert RequestNotPending(requestId, request.status);

        request.status = Status.Cancelled;
        openRequestOf[msg.sender] = 0;

        activityLog.record(
            ActivityLog.Kind.MigrationCancelled, msg.sender, request.fromScheme, request.toScheme, requestId
        );

        emit MigrationCancelled(requestId, msg.sender);
    }

    // ------------------------------------------------------------------ views

    function getRequest(uint256 requestId) external view returns (Request memory) {
        return _requests[requestId];
    }

    function statusOf(uint256 requestId) external view returns (Status) {
        return _requests[requestId].status;
    }

    /// @notice The six policy bits for a hypothetical migration from the
    ///         account's current active scheme.
    function previewMigration(address account, bytes32 toScheme)
        external
        view
        returns (bool allow, bytes1 inputs)
    {
        bytes32 fromScheme = capabilities.activeSchemeOf(account);
        if (fromScheme == bytes32(0) || fromScheme == toScheme || !schemeRegistry.isRegistered(toScheme)) {
            return (false, bytes1(0));
        }

        bool[6] memory flags = _flags(
            account, fromScheme, toScheme, capabilities.keyVersionOf(account), uint64(block.timestamp)
        );
        inputs = _pack(flags);
        allow = gate.evaluate(inputs);
    }

    /// @notice Same as `previewMigration` plus the individual bit values, for the
    ///         UI's policy trace.
    function previewMigrationDetailed(address account, bytes32 toScheme)
        external
        view
        returns (bool allow, bytes1 inputs, bool[6] memory satisfied)
    {
        bytes32 fromScheme = capabilities.activeSchemeOf(account);
        if (fromScheme == bytes32(0) || fromScheme == toScheme || !schemeRegistry.isRegistered(toScheme)) {
            return (false, bytes1(0), satisfied);
        }

        satisfied = _flags(
            account, fromScheme, toScheme, capabilities.keyVersionOf(account), uint64(block.timestamp)
        );
        inputs = _pack(satisfied);
        allow = gate.evaluate(inputs);
    }

    /// @notice Re-evaluate an existing request against current state.
    function previewRequest(uint256 requestId)
        external
        view
        returns (bool allow, bytes1 inputs, bool[6] memory satisfied)
    {
        Request storage request = _requests[requestId];
        if (request.status == Status.None) return (false, bytes1(0), satisfied);

        satisfied = _flags(
            request.account,
            request.fromScheme,
            request.toScheme,
            request.fromKeyVersion,
            request.expiresAt
        );
        inputs = _pack(satisfied);
        if (request.status != Status.Pending) {
            return (false, inputs, satisfied);
        }
        allow = gate.evaluate(inputs);
    }

    /// @notice Probe what the circuit says about arbitrary bits (diagnostics).
    function evaluateBits(bytes1 inputs) external view returns (bool) {
        return gate.evaluate(inputs);
    }

    // --------------------------------------------------------------- internal

    /// @notice Build the six bits from on-chain state.
    ///   bit0 toRegistered     target scheme registered *and active*
    ///   bit1 permitted        pair policy allows this direction
    ///   bit2 isDowngrade      target level < source level
    ///   bit3 downgradeAllowed pair policy authorises a downgrade
    ///   bit4 fromRegistered   account still declares the source scheme
    ///   bit5 stateValid       request fresh: key version, source and expiry
    /// @dev `expiresAt == 0` is used by the preview paths, where freshness is
    ///      judged against the current key version only.
    function _flags(
        address account,
        bytes32 fromScheme,
        bytes32 toScheme,
        uint32 fromKeyVersion,
        uint64 expiresAt
    ) private view returns (bool[6] memory flags) {
        flags[0] = schemeRegistry.isActive(toScheme);

        PairPolicy memory policy = _pairPolicy[fromScheme][toScheme];
        flags[1] = policy.permitted;
        flags[3] = policy.downgradeAllowed;

        uint8 fromLevel = schemeRegistry.levelOf(fromScheme);
        uint8 toLevel = schemeRegistry.levelOf(toScheme);
        flags[2] = toLevel < fromLevel;

        flags[4] = capabilities.hasDeclared(account, fromScheme);

        flags[5] = capabilities.keyVersionOf(account) == fromKeyVersion
            && capabilities.activeSchemeOf(account) == fromScheme
            && (expiresAt == 0 || block.timestamp <= expiresAt);
    }

    function _pack(bool[6] memory flags) private pure returns (bytes1) {
        uint8 value;
        for (uint256 i = 0; i < 6; i++) {
            if (flags[i]) value |= uint8(1 << i);
        }
        return bytes1(value);
    }
}

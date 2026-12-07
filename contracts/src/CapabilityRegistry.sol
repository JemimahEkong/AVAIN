// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";

import {ActivityLog} from "./ActivityLog.sol";
import {SchemeRegistry} from "./SchemeRegistry.sol";
import {CompatibilityLib} from "./libraries/CompatibilityLib.sol";

/// @title CapabilityRegistry
/// @notice Where accounts and contracts publish which cryptographic schemes they
///         claim to support, which one is currently active, and at which key
///         version.
///
/// **Every record here is a declaration.** A declaration is an assertion made by
/// the subject (or by an owner-designated registrar seeding demo data). Nothing
/// in this contract verifies a key, a signature, an implementation or key
/// custody. The only non-declared field is `VerificationStatus.Attested`, which
/// records *that a specific attestor address made a claim on chain* — not that
/// the claim is true. Contracts, events and UI copy must keep this distinction.
///
/// Subject kind is captured once, at first registration, from
/// `subject.code.length`. It is stored rather than recomputed so a contract that
/// later delegates or self-destructs cannot silently flip category.
contract CapabilityRegistry is Ownable2Step {
    enum SubjectKind {
        None,
        Account,
        Contract
    }

    enum VerificationStatus {
        Unverified,
        Attested
    }

    struct Declaration {
        bool declared;
        address declaredBy;
        uint64 declaredAt;
        VerificationStatus verification;
        address attestedBy;
    }

    struct Subject {
        SubjectKind kind;
        bool registered;
        bytes32 activeScheme;
        uint32 keyVersion;
        uint64 updatedAt;
        bytes32[] schemes;
    }

    /// @notice Bounded set per subject: the write path never loops unbounded and
    ///         `capabilitiesOf` stays cheap for the UI.
    uint256 public constant MAX_SCHEMES_PER_SUBJECT = 16;

    SchemeRegistry public immutable schemeRegistry;
    ActivityLog public immutable activityLog;

    /// @notice Set once, at wiring time, and then immutable. A settable manager
    ///         would let the owner move any subject's active scheme while
    ///         bypassing the TapeOut gate.
    address public migrationManager;

    mapping(address => bool) private _registrars;
    mapping(address => bool) private _attestors;
    mapping(address => Subject) private _subjects;
    mapping(address => mapping(bytes32 => Declaration)) private _declarations;
    address[] private _subjectList;

    event CapabilityDeclared(
        address indexed subject, bytes32 indexed schemeId, SubjectKind kind, address declaredBy
    );
    event CapabilityRevoked(address indexed subject, bytes32 indexed schemeId);
    event ActiveSchemeChanged(
        address indexed subject, bytes32 indexed fromScheme, bytes32 indexed toScheme, uint32 keyVersion
    );
    event SchemeMigrated(
        address indexed subject,
        bytes32 indexed fromScheme,
        bytes32 indexed toScheme,
        uint32 keyVersion,
        uint256 requestId
    );
    event CapabilityAttested(address indexed subject, bytes32 indexed schemeId, address indexed attestor);
    event AttestationCleared(address indexed subject, bytes32 indexed schemeId);
    event RegistrarSet(address indexed registrar, bool allowed);
    event AttestorSet(address indexed attestor, bool allowed);
    event MigrationManagerSet(address indexed manager);

    error ZeroAddress();
    error SchemeNotAvailable(bytes32 schemeId);
    error AlreadyDeclared(address subject, bytes32 schemeId);
    error SchemeNotDeclared(address subject, bytes32 schemeId);
    error CannotRevokeActiveScheme(bytes32 schemeId);
    error TooManySchemes(uint256 max);
    error DowngradeRequiresMigration(bytes32 fromScheme, bytes32 toScheme);
    error OnlyMigrationManager(address caller);
    error MigrationManagerAlreadySet(address manager);
    error NotRegistrar(address caller);
    error NotAttestor(address caller);
    error NotSelf(address caller, address subject);

    constructor(SchemeRegistry schemeRegistry_, ActivityLog activityLog_, address initialOwner)
        Ownable(initialOwner)
    {
        if (address(schemeRegistry_) == address(0) || address(activityLog_) == address(0)) {
            revert ZeroAddress();
        }
        schemeRegistry = schemeRegistry_;
        activityLog = activityLog_;
    }

    // ------------------------------------------------------------------ wiring

    /// @notice Wire the migration manager exactly once.
    /// @dev This is the only privileged path that can move a subject's active
    ///      scheme, and it is disabled immediately after deployment. There is
    ///      no owner function that performs a migration.
    function setMigrationManager(address manager) external onlyOwner {
        if (manager == address(0)) revert ZeroAddress();
        if (migrationManager != address(0)) revert MigrationManagerAlreadySet(migrationManager);
        migrationManager = manager;
        emit MigrationManagerSet(manager);
    }

    /// @notice Registrars may declare capabilities on behalf of a subject
    ///         (used to seed demo contracts, which cannot call this contract
    ///         themselves). They cannot revoke, rotate keys or migrate.
    function setRegistrar(address registrar, bool allowed) external onlyOwner {
        if (registrar == address(0)) revert ZeroAddress();
        _registrars[registrar] = allowed;
        emit RegistrarSet(registrar, allowed);
    }

    /// @notice Attestors may record an on-chain claim about a declaration.
    ///         Attestation is a claim by an identified address, not a proof.
    function setAttestor(address attestor, bool allowed) external onlyOwner {
        if (attestor == address(0)) revert ZeroAddress();
        _attestors[attestor] = allowed;
        emit AttestorSet(attestor, allowed);
    }

    function isRegistrar(address candidate) external view returns (bool) {
        return _registrars[candidate];
    }

    function isAttestor(address candidate) external view returns (bool) {
        return _attestors[candidate];
    }

    // -------------------------------------------------------------- declaring

    /// @notice Declare support for a scheme for yourself.
    /// @dev The first declaration also registers the subject, sets the active
    ///      scheme and opens key version 1.
    function declare(bytes32 schemeId) external {
        _declare(msg.sender, schemeId, msg.sender);
    }

    /// @notice Declare support for `subject` on its behalf (registrar only).
    function declareFor(address subject, bytes32 schemeId) external {
        if (!_registrars[msg.sender]) revert NotRegistrar(msg.sender);
        _declare(subject, schemeId, msg.sender);
    }

    /// @notice Declare several schemes in one transaction (same rules).
    function declareMany(bytes32[] calldata schemeIds) external {
        for (uint256 i = 0; i < schemeIds.length; i++) {
            _declare(msg.sender, schemeIds[i], msg.sender);
        }
    }

    /// @notice Withdraw a declaration you made for yourself.
    /// @dev The active scheme cannot be revoked: that would leave the subject
    ///      with a key version pointing at nothing. Rotate first, or migrate.
    function revoke(bytes32 schemeId) external {
        if (!_declarations[msg.sender][schemeId].declared) {
            revert SchemeNotDeclared(msg.sender, schemeId);
        }
        if (_subjects[msg.sender].activeScheme == schemeId) {
            revert CannotRevokeActiveScheme(schemeId);
        }

        _declarations[msg.sender][schemeId].declared = false;
        _declarations[msg.sender][schemeId].verification = VerificationStatus.Unverified;
        _declarations[msg.sender][schemeId].attestedBy = address(0);
        _removeScheme(_subjects[msg.sender], schemeId);
        _subjects[msg.sender].updatedAt = uint64(block.timestamp);

        emit CapabilityRevoked(msg.sender, schemeId);
        activityLog.record(ActivityLog.Kind.CapabilityRevoked, msg.sender, schemeId, bytes32(0), 0);
    }

    /// @notice Rotate the active scheme without migrating.
    /// @dev Only an upgrade (level >= current) is allowed here. Anything weaker
    ///      is a downgrade and must go through `MigrationManager`, where the
    ///      TapeOut circuit and the pair policy decide. Without this rule the
    ///      migration policy would be trivially bypassable.
    function setActiveScheme(bytes32 schemeId) external {
        Subject storage s = _subjects[msg.sender];
        if (!s.registered) revert SchemeNotDeclared(msg.sender, schemeId);
        if (!_declarations[msg.sender][schemeId].declared) revert SchemeNotDeclared(msg.sender, schemeId);
        if (!schemeRegistry.isActive(schemeId)) revert SchemeNotAvailable(schemeId);

        bytes32 from = s.activeScheme;
        if (from == schemeId) revert AlreadyDeclared(msg.sender, schemeId);

        uint8 fromLevel = schemeRegistry.levelOf(from);
        uint8 toLevel = schemeRegistry.levelOf(schemeId);
        if (toLevel < fromLevel) revert DowngradeRequiresMigration(from, schemeId);

        s.activeScheme = schemeId;
        s.keyVersion += 1;
        s.updatedAt = uint64(block.timestamp);

        emit ActiveSchemeChanged(msg.sender, from, schemeId, s.keyVersion);
        activityLog.record(
            ActivityLog.Kind.ActiveSchemeChanged, msg.sender, from, schemeId, s.keyVersion
        );
    }

    /// @notice Record an on-chain claim about a declaration (attestor only).
    /// @dev Not a verification of cryptography; see the contract notice.
    function setVerification(address subject, bytes32 schemeId, bool attested) external {
        if (!_attestors[msg.sender]) revert NotAttestor(msg.sender);
        Declaration storage d = _declarations[subject][schemeId];
        if (!d.declared) revert SchemeNotDeclared(subject, schemeId);

        if (attested) {
            d.verification = VerificationStatus.Attested;
            d.attestedBy = msg.sender;
            emit CapabilityAttested(subject, schemeId, msg.sender);
        } else {
            d.verification = VerificationStatus.Unverified;
            d.attestedBy = address(0);
            emit AttestationCleared(subject, schemeId);
        }
    }

    // ------------------------------------------------------------- migration

    /// @notice Apply a policy-approved migration. Callable only by the manager,
    ///         which has already consulted the TapeOut circuit.
    /// @param expectedKeyVersion the version the request was created against;
    ///        a mismatch means the request is stale and must not land.
    function applyMigration(
        address subject,
        bytes32 fromScheme,
        bytes32 toScheme,
        uint32 expectedKeyVersion,
        uint256 requestId
    ) external returns (uint32 newKeyVersion) {
        if (msg.sender != migrationManager) revert OnlyMigrationManager(msg.sender);

        Subject storage s = _subjects[subject];
        if (!s.registered) revert SchemeNotDeclared(subject, fromScheme);
        if (s.keyVersion != expectedKeyVersion) revert StaleKeyVersion(expectedKeyVersion, s.keyVersion);
        if (s.activeScheme != fromScheme) revert StaleKeyVersion(expectedKeyVersion, s.keyVersion);
        if (!schemeRegistry.isActive(toScheme)) revert SchemeNotAvailable(toScheme);

        if (!_declarations[subject][toScheme].declared) {
            if (s.schemes.length >= MAX_SCHEMES_PER_SUBJECT) revert TooManySchemes(MAX_SCHEMES_PER_SUBJECT);
            s.schemes.push(toScheme);
            _declarations[subject][toScheme] = Declaration({
                declared: true,
                declaredBy: subject,
                declaredAt: uint64(block.timestamp),
                verification: VerificationStatus.Unverified,
                attestedBy: address(0)
            });
            emit CapabilityDeclared(subject, toScheme, s.kind, subject);
        }

        s.activeScheme = toScheme;
        newKeyVersion = s.keyVersion + 1;
        s.keyVersion = newKeyVersion;
        s.updatedAt = uint64(block.timestamp);

        emit SchemeMigrated(subject, fromScheme, toScheme, newKeyVersion, requestId);
    }

    // ------------------------------------------------------------------ views

    function subjectInfo(address subject)
        external
        view
        returns (
            SubjectKind kind,
            bytes32 activeScheme,
            uint32 keyVersion,
            bool registered,
            uint64 updatedAt
        )
    {
        Subject storage s = _subjects[subject];
        return (s.kind, s.activeScheme, s.keyVersion, s.registered, s.updatedAt);
    }

    function subjectKind(address subject) external view returns (SubjectKind) {
        return _subjects[subject].kind;
    }

    function activeSchemeOf(address subject) external view returns (bytes32) {
        return _subjects[subject].activeScheme;
    }

    function keyVersionOf(address subject) external view returns (uint32) {
        return _subjects[subject].keyVersion;
    }

    function isRegisteredSubject(address subject) external view returns (bool) {
        return _subjects[subject].registered;
    }

    function hasDeclared(address subject, bytes32 schemeId) public view returns (bool) {
        return _declarations[subject][schemeId].declared;
    }

    function declarationOf(address subject, bytes32 schemeId) external view returns (Declaration memory) {
        return _declarations[subject][schemeId];
    }

    function declarationCount(address subject) external view returns (uint256) {
        return _subjects[subject].schemes.length;
    }

    /// @notice True when `schemeId` is already declared or the bounded set has room.
    function canAddScheme(address subject, bytes32 schemeId) public view returns (bool) {
        if (_declarations[subject][schemeId].declared) return true;
        return _subjects[subject].schemes.length < MAX_SCHEMES_PER_SUBJECT;
    }

    /// @notice Declared schemes with their live levels and attestation flags.
    function capabilitiesOf(address subject)
        external
        view
        returns (bytes32[] memory ids, uint8[] memory levels, bool[] memory attested)
    {
        bytes32[] storage list = _subjects[subject].schemes;
        uint256 n = list.length;

        ids = new bytes32[](n);
        levels = new uint8[](n);
        attested = new bool[](n);

        for (uint256 i = 0; i < n; i++) {
            bytes32 id = list[i];
            ids[i] = id;
            levels[i] = schemeRegistry.levelOf(id);
            attested[i] = _declarations[subject][id].verification == VerificationStatus.Attested;
        }
    }

    /// @notice Declared schemes as a `CompatibilityLib.Set`.
    function schemeSetOf(address subject) public view returns (CompatibilityLib.Set memory set) {
        bytes32[] storage list = _subjects[subject].schemes;
        uint256 n = list.length;
        set.ids = new bytes32[](n);
        set.levels = new uint8[](n);
        for (uint256 i = 0; i < n; i++) {
            set.ids[i] = list[i];
            set.levels[i] = schemeRegistry.levelOf(list[i]);
        }
    }

    /// @notice Do these two subjects declare at least one scheme in common?
    /// @dev Declarations only — see the contract notice.
    function compatibility(address a, address b)
        external
        view
        returns (bool compatible, bytes32[] memory sharedIds, uint8[] memory sharedLevels)
    {
        (sharedIds, sharedLevels) = CompatibilityLib.shared(schemeSetOf(a), schemeSetOf(b));
        compatible = sharedIds.length != 0;
    }

    function subjectCount() external view returns (uint256) {
        return _subjectList.length;
    }

    function listSubjects(uint256 offset, uint256 limit)
        external
        view
        returns (address[] memory subjects, SubjectKind[] memory kinds)
    {
        uint256 total = _subjectList.length;
        if (offset >= total || limit == 0) {
            return (new address[](0), new SubjectKind[](0));
        }

        uint256 n = total - offset;
        if (limit < n) n = limit;

        subjects = new address[](n);
        kinds = new SubjectKind[](n);
        for (uint256 i = 0; i < n; i++) {
            address subject = _subjectList[offset + i];
            subjects[i] = subject;
            kinds[i] = _subjects[subject].kind;
        }
    }

    // --------------------------------------------------------------- internal

    function _declare(address subject, bytes32 schemeId, address declaredBy) private {
        if (subject == address(0)) revert ZeroAddress();
        if (!schemeRegistry.isRegistered(schemeId)) revert SchemeNotAvailable(schemeId);
        if (!schemeRegistry.isActive(schemeId)) revert SchemeNotAvailable(schemeId);
        if (_declarations[subject][schemeId].declared) revert AlreadyDeclared(subject, schemeId);

        Subject storage s = _subjects[subject];

        if (!s.registered) {
            s.registered = true;
            s.kind = subject.code.length == 0 ? SubjectKind.Account : SubjectKind.Contract;
            s.activeScheme = schemeId;
            s.keyVersion = 1;
            _subjectList.push(subject);
        } else if (s.schemes.length >= MAX_SCHEMES_PER_SUBJECT) {
            revert TooManySchemes(MAX_SCHEMES_PER_SUBJECT);
        }

        s.schemes.push(schemeId);
        s.updatedAt = uint64(block.timestamp);
        _declarations[subject][schemeId] = Declaration({
            declared: true,
            declaredBy: declaredBy,
            declaredAt: uint64(block.timestamp),
            verification: VerificationStatus.Unverified,
            attestedBy: address(0)
        });

        emit CapabilityDeclared(subject, schemeId, s.kind, declaredBy);
        activityLog.record(ActivityLog.Kind.CapabilityDeclared, subject, schemeId, bytes32(0), 0);
    }

    /// @dev Swap-and-pop; `s.schemes` only ever holds active declarations.
    function _removeScheme(Subject storage s, bytes32 schemeId) private {
        bytes32[] storage list = s.schemes;
        uint256 len = list.length;
        for (uint256 i = 0; i < len; i++) {
            if (list[i] == schemeId) {
                list[i] = list[len - 1];
                list.pop();
                return;
            }
        }
    }

    error StaleKeyVersion(uint32 expected, uint32 actual);
}

// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";

import {ActivityLog} from "./ActivityLog.sol";

/// @title SchemeRegistry
/// @notice Canonical catalogue of cryptographic schemes known to AVAIN.
///
///         Without a single catalogue, "ECDSA" and "ecdsa " would be different
///         schemes and every compatibility answer would be meaningless. The
///         identifier is a caller-supplied `bytes32` (conventionally
///         `keccak256("ML_DSA_65")`) so it is stable and independent of display
///         text; `name` is metadata only.
///
///         `level` is a relative strength ordering (higher = stronger) used for
///         exactly one decision: whether a migration is a downgrade. It is an
///         operator-maintained ranking, **not** a security proof, and a scheme
///         being registered here does **not** mean anyone has implemented it.
contract SchemeRegistry is Ownable2Step {
    struct Scheme {
        string name;
        uint8 level;
        bool active;
        uint64 registeredAt;
    }

    /// @notice Upper bound on scheme names, in bytes.
    uint256 public constant MAX_NAME_LENGTH = 64;
    /// @notice Levels are 1..100; 0 is rejected so an unset value is never a scheme.
    uint8 public constant MIN_LEVEL = 1;
    uint8 public constant MAX_LEVEL = 100;
    /// @notice Bounded catalogue: keeps `listSchemes` and the UI cheap.
    uint256 public constant MAX_SCHEMES = 64;

    mapping(bytes32 => Scheme) private _schemes;
    bytes32[] private _ids;

    /// @notice History sink; scheme registration is a registration event.
    ActivityLog public immutable activityLog;

    event SchemeRegistered(bytes32 indexed id, string name, uint8 level);
    event SchemeUpdated(bytes32 indexed id, string name, uint8 level);
    event SchemeStatusChanged(bytes32 indexed id, bool active);

    error ZeroSchemeId();
    error SchemeAlreadyRegistered(bytes32 id);
    error SchemeNotRegistered(bytes32 id);
    error EmptySchemeName();
    error SchemeNameTooLong(uint256 length);
    error InvalidLevel(uint8 level);
    error TooManySchemes(uint256 max);

    constructor(address initialOwner, ActivityLog activityLog_) Ownable(initialOwner) {
        activityLog = activityLog_;
    }

    // ------------------------------------------------------------------ admin

    /// @notice Add a scheme to the catalogue. Duplicates are rejected so a
    ///         re-registration cannot silently change a level.
    function registerScheme(bytes32 id, string calldata name, uint8 level) external onlyOwner {
        if (id == bytes32(0)) revert ZeroSchemeId();
        if (_schemes[id].registeredAt != 0) revert SchemeAlreadyRegistered(id);
        if (_ids.length >= MAX_SCHEMES) revert TooManySchemes(MAX_SCHEMES);
        _validate(name, level);

        _schemes[id] = Scheme({
            name: name,
            level: level,
            active: true,
            registeredAt: uint64(block.timestamp)
        });
        _ids.push(id);

        emit SchemeRegistered(id, name, level);
        activityLog.record(
            ActivityLog.Kind.SchemeRegistered, address(0), id, bytes32(uint256(level)), _ids.length - 1
        );
    }

    /// @notice Update display metadata or the relative strength ranking.
    /// @dev Levels are read live by `CapabilityRegistry` and `MigrationManager`,
    ///      so a re-ranking applies to existing declarations immediately. That
    ///      is deliberate: it must not be possible to trap a subject in a scheme
    ///      whose ranking was later lowered.
    function updateScheme(bytes32 id, string calldata name, uint8 level) external onlyOwner {
        Scheme storage s = _schemes[id];
        if (s.registeredAt == 0) revert SchemeNotRegistered(id);
        _validate(name, level);

        s.name = name;
        s.level = level;

        emit SchemeUpdated(id, name, level);
        activityLog.record(
            ActivityLog.Kind.SchemeUpdated, address(0), id, bytes32(uint256(level)), 0
        );
    }

    /// @notice Enable or disable a scheme for *new* target migrations and new
    ///         declarations. Existing declarations are not deleted.
    function setSchemeActive(bytes32 id, bool active) external onlyOwner {
        Scheme storage s = _schemes[id];
        if (s.registeredAt == 0) revert SchemeNotRegistered(id);

        s.active = active;

        emit SchemeStatusChanged(id, active);
        activityLog.record(
            ActivityLog.Kind.SchemeStatusChanged, address(0), id, bytes32(uint256(active ? 1 : 0)), 0
        );
    }

    // ------------------------------------------------------------------ views

    function getScheme(bytes32 id) external view returns (Scheme memory) {
        return _schemes[id];
    }

    function isRegistered(bytes32 id) public view returns (bool) {
        return _schemes[id].registeredAt != 0;
    }

    function isActive(bytes32 id) public view returns (bool) {
        return _schemes[id].active;
    }

    /// @notice Level of a registered scheme; reverts for an unknown id.
    function levelOf(bytes32 id) external view returns (uint8) {
        if (_schemes[id].registeredAt == 0) revert SchemeNotRegistered(id);
        return _schemes[id].level;
    }

    function nameOf(bytes32 id) external view returns (string memory) {
        return _schemes[id].name;
    }

    function schemeCount() external view returns (uint256) {
        return _ids.length;
    }

    /// @notice Page through the catalogue (bounded by MAX_SCHEMES).
    function listSchemes(uint256 offset, uint256 limit)
        external
        view
        returns (bytes32[] memory ids, string[] memory names, uint8[] memory levels, bool[] memory actives)
    {
        uint256 total = _ids.length;
        if (offset >= total || limit == 0) {
            return (new bytes32[](0), new string[](0), new uint8[](0), new bool[](0));
        }

        uint256 n = total - offset;
        if (limit < n) n = limit;

        ids = new bytes32[](n);
        names = new string[](n);
        levels = new uint8[](n);
        actives = new bool[](n);

        for (uint256 i = 0; i < n; i++) {
            bytes32 id = _ids[offset + i];
            Scheme storage s = _schemes[id];
            ids[i] = id;
            names[i] = s.name;
            levels[i] = s.level;
            actives[i] = s.active;
        }
    }

    // --------------------------------------------------------------- internal

    function _validate(string calldata name, uint8 level) private pure {
        uint256 nameLength = bytes(name).length;
        if (nameLength == 0) revert EmptySchemeName();
        if (nameLength > MAX_NAME_LENGTH) revert SchemeNameTooLong(nameLength);
        if (level < MIN_LEVEL || level > MAX_LEVEL) revert InvalidLevel(level);
    }
}

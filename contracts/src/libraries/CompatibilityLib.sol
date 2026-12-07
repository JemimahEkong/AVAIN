// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title CompatibilityLib
/// @notice Pure set operations over declared scheme sets.
///
///         "Compatible" means: both sides *declare* at least one scheme in
///         common. It is a statement about declarations only. It says nothing
///         about whether either side implements the scheme correctly, uses a
///         safe library, or protects its keys. No function here verifies
///         anything cryptographic, and no caller should present its result as
///         a security audit.
library CompatibilityLib {
    /// @dev Parallel arrays: `ids[i]` declared at `levels[i]`.
    struct Set {
        bytes32[] ids;
        uint8[] levels;
    }

    /// @notice Schemes present in both sets, in the order of `a`.
    /// @dev O(n*m) with a duplicate guard; both sets are bounded (16 entries)
    ///      by the registry that produces them.
    function shared(Set memory a, Set memory b)
        internal
        pure
        returns (bytes32[] memory ids, uint8[] memory levels)
    {
        uint256 aLen = a.ids.length;
        uint256 bLen = b.ids.length;
        uint256 maxLen = aLen < bLen ? aLen : bLen;

        bytes32[] memory found = new bytes32[](maxLen);
        uint8[] memory foundLevels = new uint8[](maxLen);
        uint256 n;

        for (uint256 i = 0; i < aLen; i++) {
            bytes32 candidate = a.ids[i];
            if (candidate == bytes32(0)) continue;

            bool inB;
            for (uint256 j = 0; j < bLen; j++) {
                if (b.ids[j] == candidate) {
                    inB = true;
                    break;
                }
            }
            if (!inB) continue;

            bool seen;
            for (uint256 k = 0; k < n; k++) {
                if (found[k] == candidate) {
                    seen = true;
                    break;
                }
            }
            if (seen) continue;

            found[n] = candidate;
            foundLevels[n] = a.levels.length > i ? a.levels[i] : 0;
            n++;
        }

        ids = new bytes32[](n);
        levels = new uint8[](n);
        for (uint256 i = 0; i < n; i++) {
            ids[i] = found[i];
            levels[i] = foundLevels[i];
        }
    }

    /// @notice True when both sides declare at least one common scheme.
    function compatible(Set memory a, Set memory b) internal pure returns (bool) {
        uint256 aLen = a.ids.length;
        uint256 bLen = b.ids.length;
        for (uint256 i = 0; i < aLen; i++) {
            if (a.ids[i] == bytes32(0)) continue;
            for (uint256 j = 0; j < bLen; j++) {
                if (b.ids[j] == a.ids[i]) return true;
            }
        }
        return false;
    }

    /// @notice Strongest declared scheme in the set (highest level).
    /// @dev Ties resolve to the first entry. Returns `(0, 0)` for an empty set.
    function strongest(Set memory s) internal pure returns (bytes32 id, uint8 level) {
        for (uint256 i = 0; i < s.ids.length; i++) {
            uint8 candidate = s.levels.length > i ? s.levels[i] : 0;
            if (candidate > level) {
                level = candidate;
                id = s.ids[i];
            }
        }
    }

    /// @notice Does a subject at `have` meet a contract's `required` level?
    /// @dev Higher level = stronger. `required == 0` means "no requirement".
    function meetsStrength(uint8 have, uint8 required) internal pure returns (bool) {
        return have >= required;
    }
}

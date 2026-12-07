// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title LocalNandProcessor
/// @notice TEST DOUBLE for the TapeOut processor contract — **not** the
///         integration. It executes the *real* 70-byte policy netlist with a
///         TAP-20 NAND evaluator so the offline suite can exercise
///         `TapeoutPolicyGate` and `MigrationManager` without a network.
///
///         The genuine processor is exercised by `ForkMigration.t.sol` against
///         a fork of X Layer mainnet. Nothing here replaces those calls in
///         production: `MigrationManager` holds an immutable gate that holds an
///         immutable real processor address.
contract LocalNandProcessor {
    bytes private _netlist;
    uint32 private _nIn;
    uint32 private _nOut;

    bool public revertEval;
    bool public revertInfo;

    constructor(bytes memory netlist_, uint32 nIn_, uint32 nOut_) {
        _netlist = netlist_;
        _nIn = nIn_;
        _nOut = nOut_;
    }

    function setRevertEval(bool value) external {
        revertEval = value;
    }

    function setRevertInfo(bool value) external {
        revertInfo = value;
    }

    function netlist(uint256 id) external view returns (bytes memory) {
        require(id == 1, "no circuit");
        return _netlist;
    }

    function circuitInfo(uint256 id) external view returns (uint32, uint32, uint32, uint32) {
        if (revertInfo) revert("circuit info unavailable");
        require(id == 1, "no circuit");
        return (_nIn, _nOut, 0, uint32(_netlist.length / 7));
    }

    /// @dev Non-view on purpose: it lets `ReentrantProcessor` attempt a callback
    ///      so the test can prove TapeOut is invoked under STATICCALL.
    function eval(uint256 id, bytes calldata inputs) external virtual returns (bytes memory) {
        if (revertEval) revert("processor unavailable");
        require(id == 1, "no circuit");
        return abi.encodePacked(_compute(inputs));
    }

    function _compute(bytes calldata inputs) internal view returns (uint8) {
        uint256 gates = _netlist.length / 7;
        uint8[] memory signals = new uint8[](2 + _nIn + gates);
        signals[1] = 1;

        // Signals 2..2+nIn-1 are the inputs, LSB-first across input bytes.
        for (uint256 i = 0; i < _nIn; i++) {
            uint256 byteIndex = i / 8;
            uint8 value = byteIndex < inputs.length ? uint8(inputs[byteIndex]) : 0;
            signals[2 + i] = (value >> (i % 8)) & 1;
        }

        bytes memory list = _netlist;
        uint256 produced = 2 + _nIn;
        for (uint256 e = 0; e < gates; e++) {
            require(uint8(list[e * 7]) == 0x00, "nand only");
            uint256 a = _u24(list, e * 7 + 1);
            uint256 b = _u24(list, e * 7 + 4);
            signals[produced] = (signals[a] == 1 && signals[b] == 1) ? 0 : 1;
            produced++;
        }

        // Outputs are the last nOut signals produced.
        return signals[produced - _nOut];
    }

    function _u24(bytes memory data, uint256 p) private pure returns (uint256) {
        return (uint256(uint8(data[p])) << 16) | (uint256(uint8(data[p + 1])) << 8)
            | uint256(uint8(data[p + 2]));
    }
}

interface IMigrationExecutor {
    function executeMigration(uint256 requestId) external returns (uint32);
}

/// @notice A processor that tries to re-enter `MigrationManager` from inside
///         `eval`. Used to prove the policy call is a STATICCALL and that the
///         guard plus the caller check stop reentrancy.
contract ReentrantProcessor is LocalNandProcessor {
    address public reentryTarget;
    uint256 public reentryRequestId;

    constructor(bytes memory netlist_, uint32 nIn_, uint32 nOut_)
        LocalNandProcessor(netlist_, nIn_, nOut_)
    {}

    function setReentry(address target, uint256 requestId) external {
        reentryTarget = target;
        reentryRequestId = requestId;
    }

    function eval(uint256 id, bytes calldata inputs) external override returns (bytes memory) {
        if (reentryTarget != address(0)) {
            IMigrationExecutor(reentryTarget).executeMigration(reentryRequestId);
        }
        return abi.encodePacked(_compute(inputs));
    }
}

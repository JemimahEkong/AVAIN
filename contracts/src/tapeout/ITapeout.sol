// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title Minimal TapeOut interfaces
/// @notice Only the functions AVAIN calls, with the exact signatures verified
///         against X Layer mainnet (chain 196) on 2026-12-05. Selectors:
///         eval 0x934d06ea, circuitInfo 0x084d60f1, netlist 0x3fc4be56,
///         tapeout 0x7bd3ac1d, TAPEOUT_FEE 0xadfb2b69, nextId 0x61b8ce8c,
///         createCPU 0x47f9b5fd, cpuCount 0xa94da8a7, cpuAt 0x4bc7cbbd,
///         isCPU 0x5f5a364f, mint (transistors, ERC-1155).
interface ITapeoutFactory {
    function createCPU(
        string calldata name,
        string calldata symbol,
        string calldata story,
        uint256 transistorSupply,
        uint256 mintPrice
    ) external payable returns (address transistors, address circuits);

    function deployFee() external view returns (uint256);
    function protocolFee() external view returns (uint256);
    function cpuCount() external view returns (uint256);
    function cpuAt(uint256 i) external view returns (address);
    function isCPU(address candidate) external view returns (bool);
    function isSealed() external view returns (bool);
    function owner() external view returns (address);
}

interface ITapeoutCircuits {
    /// @dev Reverts "has latch: use step" when the circuit has LATCH state.
    function eval(uint256 id, bytes calldata inputs) external view returns (bytes memory);

    function step(
        uint256 id,
        bytes calldata state,
        bytes calldata inputs
    ) external view returns (bytes memory newState, bytes memory outputs);

    function circuitInfo(uint256 id)
        external
        view
        returns (uint32 nIn, uint32 nOut, uint32 nState, uint32 gateCount);

    function netlist(uint256 id) external view returns (bytes memory);

    /// @dev Misnamed on chain: returns the LAST assigned id (= circuit count).
    function nextId() external view returns (uint256);

    function transistors() external view returns (address);
    function TAPEOUT_FEE() external view returns (uint256);
    function factory() external view returns (address);
    function ownerOf(uint256 tokenId) external view returns (address);

    /// @dev msg.value must equal TAPEOUT_FEE() EXACTLY (overpayment reverts).
    function tapeout(bytes calldata netlist, uint32 nIn, uint32 nOut)
        external
        payable
        returns (uint256 id);

    event TapedOut(uint256 indexed circuitId, address indexed author, uint32 gateCount, uint32 nState);
}

interface ITapeoutTransistors {
    /// @dev id 0 = NAND, id 1 = LATCH.
    function mint(uint256 id, uint256 amount) external payable;
    function mintPrice() external view returns (uint256);
    function protocolFee() external view returns (uint256);
    function supplyCap() external view returns (uint256);
    function minted() external view returns (uint256);
    function circuits() external view returns (address);
    function cpuName() external view returns (string memory);
    function balanceOf(address account, uint256 id) external view returns (uint256);
}

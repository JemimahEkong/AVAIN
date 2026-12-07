// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "forge-std/Script.sol";

import {PolicySpec} from "../src/PolicySpec.sol";
import {ITapeoutFactory} from "../src/tapeout/ITapeout.sol";

/// @notice Read-only preflight for an X Layer mainnet deployment.
///
///         This script NEVER broadcasts. Run it with a plain
///         `forge script script/Preflight.s.sol --rpc-url $MAINNET_RPC`.
///         It prints one PASS/FAIL line per check and reverts at the end if
///         anything failed, so a wrapper script can rely on the exit code.
///
///         Every value is read fresh from the network. Nothing is assumed from
///         an earlier session, and no address is hard-coded except the set of
///         local Anvil addresses that must never appear in a mainnet config.
contract Preflight is Script {
    /// @dev keccak256 of PolicySpec.NETLIST; the value TapeoutPolicyGate pins.
    bytes32 internal constant EXPECTED_DIGEST =
        0x455a8e4be471a5b9a57745277b8c63241c89b7b40af35d91aeb155cb9e8d18fc;

    /// @dev ERC-1967 implementation slot (factory is a UUPS proxy).
    bytes32 internal constant IMPL_SLOT =
        0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc;

    uint256 internal passes;
    uint256 internal fails;

    function run() external {
        address deployer = vm.envOr("DEPLOYER", address(0));
        address factory = vm.envOr("TAPEOUT_FACTORY", address(0));
        address bem = vm.envOr("BEM_TOKEN", address(0));
        uint256 minOkb = vm.envOr("MIN_OKB_WEI", uint256(0.01 ether));
        uint256 minBem = vm.envOr("MIN_BEM_UNITS", uint256(12_000_000)); // 0.12 BEM

        console.log("");
        console.log("AVAIN mainnet preflight (read-only, no transactions)");
        console.log("--------------------------------------------------");

        // ---------------------------------------------------------- network
        _check("chain id is 196", block.chainid == 196, string.concat("chain id ", vm.toString(block.chainid)));
        _check("rpc is reachable", block.number > 0, string.concat("block ", vm.toString(block.number)));

        // -------------------------------------------------------- addresses
        _check("deployer is set", deployer != address(0), vm.toString(deployer));
        _check("factory is set", factory != address(0), vm.toString(factory));
        _check("BEM token is set", bem != address(0), vm.toString(bem));
        _check("deployer is not a local Anvil address", !_isLocalAnvil(deployer), vm.toString(deployer));
        _check("factory is not a local Anvil address", !_isLocalAnvil(factory), vm.toString(factory));
        _check("BEM token is not a local Anvil address", !_isLocalAnvil(bem), vm.toString(bem));

        // ----------------------------------------------------------- policy
        _check(
            "netlist is exactly 70 bytes",
            PolicySpec.NETLIST.length == 70,
            string.concat(vm.toString(PolicySpec.NETLIST.length), " bytes")
        );
        _check(
            "policy shape is 6 in / 1 out / 10 gates",
            PolicySpec.N_IN == 6 && PolicySpec.N_OUT == 1 && PolicySpec.GATE_COUNT == 10,
            "6/1/10"
        );
        _check(
            "policy digest matches the pinned value",
            PolicySpec.digest() == EXPECTED_DIGEST,
            vm.toString(PolicySpec.digest())
        );

        // ---------------------------------------------------------- factory
        bool factoryHasCode = factory.code.length > 0;
        _check("factory has code", factoryHasCode, factoryHasCode ? "deployed" : "NO CODE");

        if (factoryHasCode) {
            bytes32 impl = vm.load(factory, IMPL_SLOT);
            _check("factory is an ERC-1967 proxy with an implementation", uint256(impl) != 0, vm.toString(impl));

            (bool okSealed, bytes memory retSealed) = factory.staticcall(abi.encodeWithSelector(ITapeoutFactory.isSealed.selector));
            if (okSealed && retSealed.length == 32) {
                bool isSealedFlag = abi.decode(retSealed, (bool));
                _check(
                    "factory accepts new processors (not sealed)",
                    !isSealedFlag,
                    isSealedFlag ? "SEALED" : "open"
                );
            } else {
                _fail("factory isSealed() could not be read", "interface mismatch?");
            }

            uint256 deployFee = _readUint(factory, ITapeoutFactory.deployFee.selector, "factory deployFee()");
            uint256 protocolFee = _readUint(factory, ITapeoutFactory.protocolFee.selector, "factory protocolFee()");
            uint256 cpuCount = _readUint(factory, ITapeoutFactory.cpuCount.selector, "factory cpuCount()");

            console.log("  info: deployFee    ", deployFee, "(BEM units, 8 decimals)");
            console.log("  info: protocolFee  ", protocolFee, "(BEM units, per mint tx)");
            console.log("  info: cpuCount     ", cpuCount, "(processors so far)");
            _check("deployFee is non-zero", deployFee > 0, vm.toString(deployFee));
        }

        // -------------------------------------------------------------- BEM
        bool bemHasCode = bem.code.length > 0;
        _check("BEM token has code", bemHasCode, bemHasCode ? "deployed" : "NO CODE");

        if (bemHasCode && deployer != address(0)) {
            (bool okSym, bytes memory symData) = bem.staticcall(abi.encodeWithSignature("symbol()"));
            string memory symbol = okSym && symData.length > 32 ? _trimmedString(symData) : "?";
            _check("BEM symbol is BEM", _eq(symbol, "BEM"), symbol);

            (bool okDec, bytes memory decData) = bem.staticcall(abi.encodeWithSignature("decimals()"));
            uint8 decimals = okDec && decData.length == 32 ? uint8(abi.decode(decData, (uint256))) : 0;
            _check("BEM decimals is 8", decimals == 8, vm.toString(uint256(decimals)));

            uint256 okbBal = deployer.balance;
            _check(
                "deployer has enough OKB for gas",
                okbBal >= minOkb,
                string.concat(vm.toString(okbBal), " wei >= ", vm.toString(minOkb))
            );

            uint256 bemBal = _readBalance(bem, deployer);
            _check(
                "deployer has enough BEM (create + mint fees)",
                bemBal >= minBem,
                string.concat(vm.toString(bemBal), " >= ", vm.toString(minBem))
            );

            if (factoryHasCode) {
                // Advisory only: CreateProcessor.s.sol approves BEM itself, so a
                // zero allowance is normal on a fresh wallet.
                uint256 allowance = _readAllowance(bem, deployer, factory);
                uint256 fee = _readUint(factory, ITapeoutFactory.deployFee.selector, "deployFee()");
                console.log("  info: BEM allowance to factory", allowance);
                _check(
                    "BEM approval for the factory will be in place",
                    true,
                    allowance >= fee ? "already approved" : "CreateProcessor approves it"
                );
            }
        }

        // ---------------------------------------------------------- summary
        console.log("--------------------------------------------------");
        console.log("checks passed:", passes);
        console.log("checks failed:", fails);
        if (fails == 0) {
            console.log("PREFLIGHT: PASS");
        } else {
            console.log("PREFLIGHT: FAIL - do not deploy");
            revert("preflight failed");
        }
    }

    // ------------------------------------------------------------- helpers

    function _check(string memory label, bool ok, string memory detail) internal {
        if (ok) {
            passes++;
            console.log(string.concat("[PASS] ", label, " :: ", detail));
        } else {
            fails++;
            console.log(string.concat("[FAIL] ", label, " :: ", detail));
        }
    }

    function _fail(string memory label, string memory detail) internal {
        _check(label, false, detail);
    }

    function _readUint(address target, bytes4 sel, string memory label) internal returns (uint256) {
        (bool ok, bytes memory data) = target.staticcall(abi.encodeWithSelector(sel));
        if (!ok || data.length != 32) {
            _fail(label, "call reverted or bad return");
            return 0;
        }
        return abi.decode(data, (uint256));
    }

    function _readBalance(address token, address who) internal returns (uint256) {
        (bool ok, bytes memory data) = token.staticcall(abi.encodeWithSignature("balanceOf(address)", who));
        if (!ok || data.length != 32) {
            _fail("BEM balanceOf could not be read", "interface mismatch?");
            return 0;
        }
        return abi.decode(data, (uint256));
    }

    function _readAllowance(address token, address owner, address spender) internal returns (uint256) {
        (bool ok, bytes memory data) =
            token.staticcall(abi.encodeWithSignature("allowance(address,address)", owner, spender));
        if (!ok || data.length != 32) return 0;
        return abi.decode(data, (uint256));
    }

    function _trimmedString(bytes memory data) internal pure returns (string memory) {
        // abi.encode(string) = offset(32) | length(32) | payload
        if (data.length < 64) return "?";
        uint256 len;
        assembly {
            len := mload(add(data, 64))
        }
        if (len == 0 || len > 64) return "?";
        bytes memory out = new bytes(len);
        for (uint256 i = 0; i < len; i++) {
            out[i] = data[64 + i];
        }
        return string(out);
    }

    function _eq(string memory a, string memory b) internal pure returns (bool) {
        return keccak256(bytes(a)) == keccak256(bytes(b));
    }

    /// @dev Addresses from the local Anvil deployment (chain 31337). If any of
    ///      these appears in a mainnet config, the run is aborted: deploying
    ///      against them would silently read stale local state.
    function _isLocalAnvil(address candidate) internal pure returns (bool) {
        return candidate == 0x1291Be112d480055DaFd8a610b7d1e203891C274 // ActivityLog
            || candidate == 0x5f3f1dBD7B74C6B46e8c44f98792A1dAf8d69154 // SchemeRegistry
            || candidate == 0xb7278A61aa25c888815aFC32Ad3cC52fF24fE575 // CapabilityRegistry
            || candidate == 0x1fA02b2d6A771842690194Cf62D91bdd92BfE28d // TapeoutPolicyGate
            || candidate == 0xdbC43Ba45381e02825b14322cDdd15eC4B3164E6 // MigrationManager
            || candidate == 0xFeAc623d23146f6b423d7dBF4F757D0699EF66Ba // processor
            || candidate == 0xCfE99146590A98fCF86b91CC2bdb2ba9881C2FEC; // transistors
    }
}

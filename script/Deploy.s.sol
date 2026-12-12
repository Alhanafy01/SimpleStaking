// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.30;

import {Script, console} from "forge-std/Script.sol";
import {SimpleStaking} from "../src/SimpleStaking.sol";

/// @notice Deploys SimpleStaking. The constructor takes no arguments.
/// @dev The signer is chosen on the command line (`--private-key`, `--account` or
///      `--ledger`), so this script never reads a key itself. See README.
contract Deploy is Script {
    function run() external returns (SimpleStaking staking) {
        vm.startBroadcast();
        staking = new SimpleStaking();
        vm.stopBroadcast();

        console.log("SimpleStaking deployed at", address(staking));
    }
}

// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.30;

import {Test} from "forge-std/Test.sol";
import {Deploy} from "../script/Deploy.s.sol";
import {SimpleStaking} from "../src/SimpleStaking.sol";

contract DeployTest is Test {
    function test_DeployScript_DeploysWorkingContract() public {
        SimpleStaking staking = new Deploy().run();

        assertGt(address(staking).code.length, 0);
        assertEq(staking.contractBalance(), 0);

        staking.deposit{value: 1 ether}();
        assertEq(staking.balances(address(this)), 1 ether);
    }
}

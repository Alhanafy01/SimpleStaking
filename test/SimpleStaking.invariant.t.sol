// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.30;

import {Test} from "forge-std/Test.sol";
import {SimpleStaking} from "../src/SimpleStaking.sol";

/// @dev Drives random deposits and withdrawals from a fixed set of actors
///      and keeps its own record of what each actor should have.
contract StakingHandler is Test {
    SimpleStaking internal staking;

    address[] public actors;
    mapping(address => uint256) public expected;
    uint256 public totalDeposited;
    uint256 public totalWithdrawn;

    constructor(SimpleStaking staking_) {
        staking = staking_;
        for (uint256 i = 0; i < 5; i++) {
            address actor = makeAddr(string.concat("actor", vm.toString(i)));
            actors.push(actor);
            vm.deal(actor, 1_000 ether);
        }
    }

    function actorCount() external view returns (uint256) {
        return actors.length;
    }

    function deposit(uint256 actorSeed, uint256 amount) external {
        address actor = actors[actorSeed % actors.length];
        if (actor.balance == 0) return;
        amount = _bound(amount, 1, actor.balance);

        vm.prank(actor);
        staking.deposit{value: amount}();

        expected[actor] += amount;
        totalDeposited += amount;
    }

    function withdraw(uint256 actorSeed, uint256 amount) external {
        address actor = actors[actorSeed % actors.length];
        uint256 balance = staking.balances(actor);
        if (balance == 0) return;
        amount = _bound(amount, 1, balance);

        vm.prank(actor);
        staking.withdraw(amount);

        expected[actor] -= amount;
        totalWithdrawn += amount;
    }
}

contract SimpleStakingInvariantTest is Test {
    SimpleStaking internal staking;
    StakingHandler internal handler;

    function setUp() public {
        staking = new SimpleStaking();
        handler = new StakingHandler(staking);
        targetContract(address(handler));
    }

    /// @dev The ETH held equals the sum of all tracked balances.
    function invariant_ContractBalanceEqualsSumOfBalances() public view {
        uint256 sum;
        for (uint256 i = 0; i < handler.actorCount(); i++) {
            sum += staking.balances(handler.actors(i));
        }
        assertEq(address(staking).balance, sum);
        assertEq(staking.contractBalance(), sum);
    }

    /// @dev Each actor's on-chain balance matches the handler's own bookkeeping.
    function invariant_BalancesMatchExpected() public view {
        for (uint256 i = 0; i < handler.actorCount(); i++) {
            address actor = handler.actors(i);
            assertEq(staking.balances(actor), handler.expected(actor));
        }
    }

    /// @dev Nothing is created or lost: held ETH is deposits minus withdrawals.
    function invariant_HeldEqualsDepositedMinusWithdrawn() public view {
        assertEq(address(staking).balance, handler.totalDeposited() - handler.totalWithdrawn());
    }
}

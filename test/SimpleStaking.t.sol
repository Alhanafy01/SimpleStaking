// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.30;

import {Test} from "forge-std/Test.sol";
import {SimpleStaking} from "../src/SimpleStaking.sol";

/// @dev Has no receive or fallback function, so any ETH sent to it fails.
contract RejectingReceiver {
    SimpleStaking internal staking;

    constructor(SimpleStaking staking_) {
        staking = staking_;
    }

    function deposit() external payable {
        staking.deposit{value: msg.value}();
    }

    function withdraw(uint256 amount) external {
        staking.withdraw(amount);
    }
}

/// @dev Tries to withdraw again from inside its receive function.
///      If the inner call fails, the whole withdrawal fails with it.
contract ReentrancyAttacker {
    SimpleStaking internal staking;
    uint256 public reentryAttempts;

    constructor(SimpleStaking staking_) {
        staking = staking_;
    }

    function attack() external payable {
        staking.deposit{value: msg.value}();
        staking.withdraw(msg.value);
    }

    receive() external payable {
        if (reentryAttempts == 0) {
            reentryAttempts++;
            staking.withdraw(msg.value);
        }
    }
}

/// @dev Same attack, but swallows the failed re-entry so the outer withdrawal
///      can complete. Shows that the attacker gets back only what it deposited.
contract SwallowingReentrancyAttacker {
    SimpleStaking internal staking;
    bool public reentryReverted;
    bytes public reentryError;

    constructor(SimpleStaking staking_) {
        staking = staking_;
    }

    function attack() external payable {
        staking.deposit{value: msg.value}();
        staking.withdraw(msg.value);
    }

    receive() external payable {
        if (!reentryReverted) {
            try staking.withdraw(msg.value) {}
            catch (bytes memory err) {
                reentryReverted = true;
                reentryError = err;
            }
        }
    }
}

contract SimpleStakingTest is Test {
    SimpleStaking internal staking;

    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");

    event Deposited(address indexed user, uint256 amount);
    event Withdrawn(address indexed user, uint256 amount);

    function setUp() public {
        staking = new SimpleStaking();
        vm.deal(alice, 100 ether);
        vm.deal(bob, 100 ether);
    }

    // ------------------------------------------------------------------
    // deposit
    // ------------------------------------------------------------------

    function test_Deposit_CreditsSenderAndHoldsEth() public {
        vm.prank(alice);
        staking.deposit{value: 1 ether}();

        assertEq(staking.balances(alice), 1 ether);
        assertEq(address(staking).balance, 1 ether);
        assertEq(staking.contractBalance(), 1 ether);
        assertEq(alice.balance, 99 ether);
    }

    function test_Deposit_AccumulatesAcrossCalls() public {
        vm.startPrank(alice);
        staking.deposit{value: 1 ether}();
        staking.deposit{value: 2 ether}();
        vm.stopPrank();

        assertEq(staking.balances(alice), 3 ether);
    }

    function test_Deposit_TracksUsersSeparately() public {
        vm.prank(alice);
        staking.deposit{value: 1 ether}();
        vm.prank(bob);
        staking.deposit{value: 4 ether}();

        assertEq(staking.balances(alice), 1 ether);
        assertEq(staking.balances(bob), 4 ether);
        assertEq(staking.contractBalance(), 5 ether);
    }

    function test_Deposit_EmitsDeposited() public {
        vm.expectEmit(true, false, false, true, address(staking));
        emit Deposited(alice, 1 ether);

        vm.prank(alice);
        staking.deposit{value: 1 ether}();
    }

    function test_RevertWhen_DepositIsZero() public {
        vm.expectRevert(SimpleStaking.ZeroAmount.selector);
        vm.prank(alice);
        staking.deposit{value: 0}();
    }

    // ------------------------------------------------------------------
    // withdraw
    // ------------------------------------------------------------------

    function test_Withdraw_Full() public {
        vm.startPrank(alice);
        staking.deposit{value: 1 ether}();
        staking.withdraw(1 ether);
        vm.stopPrank();

        assertEq(staking.balances(alice), 0);
        assertEq(staking.contractBalance(), 0);
        assertEq(alice.balance, 100 ether);
    }

    function test_Withdraw_Partial() public {
        vm.startPrank(alice);
        staking.deposit{value: 3 ether}();
        staking.withdraw(1 ether);
        vm.stopPrank();

        assertEq(staking.balances(alice), 2 ether);
        assertEq(staking.contractBalance(), 2 ether);
        assertEq(alice.balance, 98 ether);
    }

    function test_Withdraw_DoesNotTouchOtherUsers() public {
        vm.prank(alice);
        staking.deposit{value: 1 ether}();
        vm.prank(bob);
        staking.deposit{value: 2 ether}();

        vm.prank(alice);
        staking.withdraw(1 ether);

        assertEq(staking.balances(bob), 2 ether);
        assertEq(staking.contractBalance(), 2 ether);
    }

    function test_Withdraw_EmitsWithdrawn() public {
        vm.prank(alice);
        staking.deposit{value: 1 ether}();

        vm.expectEmit(true, false, false, true, address(staking));
        emit Withdrawn(alice, 1 ether);

        vm.prank(alice);
        staking.withdraw(1 ether);
    }

    function test_RevertWhen_WithdrawIsZero() public {
        vm.prank(alice);
        staking.deposit{value: 1 ether}();

        vm.expectRevert(SimpleStaking.ZeroAmount.selector);
        vm.prank(alice);
        staking.withdraw(0);
    }

    function test_RevertWhen_WithdrawExceedsBalance() public {
        vm.prank(alice);
        staking.deposit{value: 1 ether}();

        vm.expectRevert(abi.encodeWithSelector(SimpleStaking.InsufficientBalance.selector, 2 ether, 1 ether));
        vm.prank(alice);
        staking.withdraw(2 ether);
    }

    function test_RevertWhen_WithdrawWithoutDeposit() public {
        // Bob cannot take Alice's ETH.
        vm.prank(alice);
        staking.deposit{value: 1 ether}();

        vm.expectRevert(abi.encodeWithSelector(SimpleStaking.InsufficientBalance.selector, 1 ether, 0));
        vm.prank(bob);
        staking.withdraw(1 ether);
    }

    function test_RevertWhen_ReceiverRejectsEth() public {
        RejectingReceiver receiver = new RejectingReceiver(staking);
        receiver.deposit{value: 1 ether}();

        vm.expectRevert(SimpleStaking.TransferFailed.selector);
        receiver.withdraw(1 ether);

        // The failed withdrawal is fully rolled back.
        assertEq(staking.balances(address(receiver)), 1 ether);
        assertEq(staking.contractBalance(), 1 ether);
    }

    // ------------------------------------------------------------------
    // plain ETH transfers
    // ------------------------------------------------------------------

    function test_RevertWhen_PlainEthSent() public {
        vm.prank(alice);
        (bool success, bytes memory err) = address(staking).call{value: 1 ether}("");

        assertFalse(success);
        assertEq(err, abi.encodeWithSelector(SimpleStaking.UseDeposit.selector));
        assertEq(staking.contractBalance(), 0);
    }

    function test_RevertWhen_UnknownFunctionCalled() public {
        vm.prank(alice);
        (bool success,) = address(staking).call{value: 1 ether}(abi.encodeWithSignature("stake()"));

        assertFalse(success);
        assertEq(staking.contractBalance(), 0);
    }

    // ------------------------------------------------------------------
    // reentrancy
    // ------------------------------------------------------------------

    function test_Reentrancy_AttackReverts() public {
        // Honest users' ETH sits in the contract as a target.
        vm.prank(alice);
        staking.deposit{value: 10 ether}();

        ReentrancyAttacker attacker = new ReentrancyAttacker(staking);

        // The inner withdraw fails the balance check (balance is already 0),
        // so the ETH transfer to the attacker fails and the outer call reverts.
        vm.expectRevert(SimpleStaking.TransferFailed.selector);
        attacker.attack{value: 1 ether}();

        assertEq(staking.contractBalance(), 10 ether);
        assertEq(staking.balances(alice), 10 ether);
        assertEq(staking.balances(address(attacker)), 0);
        assertEq(address(attacker).balance, 0);
    }

    function test_Reentrancy_AttackerGetsOnlyOwnDeposit() public {
        vm.prank(alice);
        staking.deposit{value: 10 ether}();

        SwallowingReentrancyAttacker attacker = new SwallowingReentrancyAttacker(staking);
        attacker.attack{value: 1 ether}();

        // The re-entrant call was attempted and rejected by the balance check.
        assertTrue(attacker.reentryReverted());
        assertEq(
            attacker.reentryError(), abi.encodeWithSelector(SimpleStaking.InsufficientBalance.selector, 1 ether, 0)
        );

        // The attacker got back exactly its own 1 ether and nothing more.
        assertEq(address(attacker).balance, 1 ether);
        assertEq(staking.balances(address(attacker)), 0);
        assertEq(staking.contractBalance(), 10 ether);
        assertEq(staking.balances(alice), 10 ether);
    }

    // ------------------------------------------------------------------
    // fuzz
    // ------------------------------------------------------------------

    function testFuzz_Deposit(uint256 amount) public {
        amount = _bound(amount, 1, 100 ether);

        vm.prank(alice);
        staking.deposit{value: amount}();

        assertEq(staking.balances(alice), amount);
        assertEq(staking.contractBalance(), amount);
    }

    function testFuzz_DepositThenWithdraw(uint256 depositAmount, uint256 withdrawAmount) public {
        depositAmount = _bound(depositAmount, 1, 100 ether);
        withdrawAmount = _bound(withdrawAmount, 1, depositAmount);

        vm.startPrank(alice);
        staking.deposit{value: depositAmount}();
        staking.withdraw(withdrawAmount);
        vm.stopPrank();

        assertEq(staking.balances(alice), depositAmount - withdrawAmount);
        assertEq(staking.contractBalance(), depositAmount - withdrawAmount);
        assertEq(alice.balance, 100 ether - depositAmount + withdrawAmount);
    }

    function testFuzz_RevertWhen_WithdrawExceedsBalance(uint256 depositAmount, uint256 withdrawAmount) public {
        depositAmount = _bound(depositAmount, 1, 100 ether);
        withdrawAmount = _bound(withdrawAmount, depositAmount + 1, type(uint256).max);

        vm.prank(alice);
        staking.deposit{value: depositAmount}();

        vm.expectRevert(
            abi.encodeWithSelector(SimpleStaking.InsufficientBalance.selector, withdrawAmount, depositAmount)
        );
        vm.prank(alice);
        staking.withdraw(withdrawAmount);
    }

    function testFuzz_TwoUsersAreIndependent(uint256 aliceAmount, uint256 bobAmount, uint256 aliceWithdraw) public {
        aliceAmount = _bound(aliceAmount, 1, 100 ether);
        bobAmount = _bound(bobAmount, 1, 100 ether);
        aliceWithdraw = _bound(aliceWithdraw, 1, aliceAmount);

        vm.prank(alice);
        staking.deposit{value: aliceAmount}();
        vm.prank(bob);
        staking.deposit{value: bobAmount}();
        vm.prank(alice);
        staking.withdraw(aliceWithdraw);

        assertEq(staking.balances(alice), aliceAmount - aliceWithdraw);
        assertEq(staking.balances(bob), bobAmount);
        assertEq(staking.contractBalance(), aliceAmount - aliceWithdraw + bobAmount);
    }
}

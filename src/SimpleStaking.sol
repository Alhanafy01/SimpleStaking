// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.30;

/// @title SimpleStaking
/// @notice Lets any address deposit ETH and withdraw it again at any time.
/// @dev There is no owner, no admin function and no reward logic. The contract only
///      holds ETH on behalf of depositors and tracks each depositor's balance.
///      Withdrawals follow checks-effects-interactions: the balance is reduced
///      before ETH is sent, so a re-entering caller cannot withdraw more than it owns.
contract SimpleStaking {
    /// @notice ETH currently deposited by each address, in wei.
    mapping(address => uint256) public balances;

    /// @notice Emitted when `user` deposits `amount` wei.
    event Deposited(address indexed user, uint256 amount);

    /// @notice Emitted when `user` withdraws `amount` wei.
    event Withdrawn(address indexed user, uint256 amount);

    /// @notice Thrown when a deposit or withdrawal amount is zero.
    error ZeroAmount();

    /// @notice Thrown when a withdrawal exceeds the caller's balance.
    error InsufficientBalance(uint256 requested, uint256 available);

    /// @notice Thrown when sending ETH back to the caller fails.
    error TransferFailed();

    /// @notice Thrown when ETH is sent without calling `deposit`.
    error UseDeposit();

    /// @notice Deposit the ETH sent with this call and credit it to the caller.
    function deposit() external payable {
        if (msg.value == 0) revert ZeroAmount();

        balances[msg.sender] += msg.value;

        emit Deposited(msg.sender, msg.value);
    }

    /// @notice Withdraw `amount` wei of the caller's deposited ETH.
    /// @param amount The amount to withdraw, in wei.
    function withdraw(uint256 amount) external {
        // Checks
        if (amount == 0) revert ZeroAmount();
        uint256 available = balances[msg.sender];
        if (amount > available) revert InsufficientBalance(amount, available);

        // Effects
        balances[msg.sender] = available - amount;
        emit Withdrawn(msg.sender, amount);

        // Interactions
        (bool success,) = msg.sender.call{value: amount}("");
        if (!success) revert TransferFailed();
    }

    /// @notice Total ETH held by the contract, in wei.
    function contractBalance() external view returns (uint256) {
        return address(this).balance;
    }

    /// @notice Rejects plain ETH transfers so every wei held is tracked in `balances`.
    /// @dev ETH can still be forced in (for example via `selfdestruct` from another
    ///      contract); such ETH is not credited to anyone and cannot be withdrawn.
    receive() external payable {
        revert UseDeposit();
    }
}

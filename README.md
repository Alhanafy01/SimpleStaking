# SimpleStaking

[![CI](https://github.com/Alhanafy01/SimpleStaking/actions/workflows/test.yml/badge.svg)](https://github.com/Alhanafy01/SimpleStaking/actions/workflows/test.yml)

A small Solidity contract that lets any address deposit ETH and withdraw it again at any time, with the balance of every depositor tracked on-chain. It is deliberately minimal: there are no rewards, no lock-up period and no owner. The point of the repository is a clean, well-tested implementation of the deposit/withdraw pattern, built and tested with [Foundry](https://github.com/foundry-rs/foundry).

## What the contract does

`src/SimpleStaking.sol` (Solidity `0.8.30`):

| Function | Behaviour |
| --- | --- |
| `deposit()` payable | Credits `msg.value` to the caller. Reverts with `ZeroAmount` if no ETH is sent. Emits `Deposited(user, amount)`. |
| `withdraw(uint256 amount)` | Sends `amount` wei back to the caller. Reverts with `ZeroAmount` for 0, `InsufficientBalance(requested, available)` if the caller has less, and `TransferFailed` if the ETH transfer fails. Emits `Withdrawn(user, amount)`. |
| `balances(address)` view | ETH currently deposited by an address. |
| `contractBalance()` view | Total ETH held by the contract. |
| `receive()` | Always reverts with `UseDeposit`. Plain ETH transfers are rejected. |

## Design decisions and security reasoning

**Checks-effects-interactions (CEI).** `withdraw` checks the amount and the caller's balance, then reduces the balance and emits the event, and only then sends ETH with a low-level `call`. The external call is the last thing the function does. If the receiving contract re-enters `withdraw` during that call, its balance has already been reduced, so the re-entrant call fails the balance check.

**Why there is no reentrancy guard.** The contract has a single external call, it is the last statement of `withdraw`, and there is no other state a re-entrant caller could read in an inconsistent state. CEI alone is enough here, so a `nonReentrant` modifier would add code and gas without adding protection. This is not just asserted: two tests use real attacker contracts (see below) and show that re-entry is rejected and the attacker never receives more than it deposited. If the contract grew more external calls or functions that share state, a guard would be worth adding.

**Why `call` and not `transfer`.** `transfer` forwards only 2300 gas, which breaks withdrawals to smart-contract wallets. `call` forwards all gas, which is safe here because of CEI, and its return value is checked.

**Plain ETH is rejected.** `receive()` reverts, so every wei that enters through normal means is credited to someone in `balances`. Otherwise ETH sent by mistake would be locked forever, because nothing could withdraw it. Calls to unknown functions also revert, because there is no `fallback`.

**No owner or admin.** Nobody can pause the contract, change rules, or move user funds. Each address can only ever withdraw its own balance. This removes a whole class of risk (a stolen or malicious admin key) and keeps the trust model simple: what you read in the code is all the contract can do.

**Custom errors and events.** Custom errors are cheaper than revert strings and carry useful data (`InsufficientBalance` reports the requested and available amounts). Events let a front end or indexer follow deposits and withdrawals without reading storage.

**Pinned compiler.** The pragma is pinned to `0.8.30` (and `solc_version` in `foundry.toml`) so every build uses the same compiler. Solidity 0.8 has checked arithmetic, so balance overflows and underflows revert.

## Tests

All tests are in `test/`:

- `SimpleStaking.t.sol`
  - Unit tests for every function and every revert path (`ZeroAmount` on deposit and withdraw, `InsufficientBalance`, `TransferFailed`, `UseDeposit`, unknown function calls).
  - Event tests for `Deposited` and `Withdrawn` using `vm.expectEmit`.
  - Fuzz tests for deposit, deposit-then-withdraw, over-withdrawal, and two independent users.
  - Reentrancy tests with two attacker contracts:
    - `ReentrancyAttacker` re-enters `withdraw` from its `receive` function. The re-entrant call fails, so the whole withdrawal reverts with `TransferFailed` and all balances are unchanged.
    - `SwallowingReentrancyAttacker` catches the failed re-entry so the outer withdrawal can finish. The test checks that the re-entrant call was rejected with `InsufficientBalance(1 ether, 0)` and that the attacker ends up with exactly the 1 ether it deposited, while other users' 10 ether stays in the contract.
- `SimpleStaking.invariant.t.sol`: a handler makes random deposits and withdrawals from five actors. Invariants checked after every call sequence:
  - the contract's ETH balance equals the sum of all tracked balances;
  - every on-chain balance matches the handler's own bookkeeping;
  - ETH held equals total deposited minus total withdrawn.
- `Deploy.t.sol`: runs the deploy script and checks the deployed contract works.

### Test output

`forge test -vv` (Foundry 1.5.1-stable, default profile; invariant call tables omitted):

```text
Ran 1 test for test/Deploy.t.sol:DeployTest
[PASS] test_DeployScript_DeploysWorkingContract() (gas: 1026594)

Ran 21 tests for test/SimpleStaking.t.sol:SimpleStakingTest
[PASS] testFuzz_Deposit(uint256) (runs: 1000, μ: 46348, ~: 45731)
[PASS] testFuzz_DepositThenWithdraw(uint256,uint256) (runs: 1000, μ: 59180, ~: 59838)
[PASS] testFuzz_RevertWhen_WithdrawExceedsBalance(uint256,uint256) (runs: 1000, μ: 46717, ~: 47090)
[PASS] testFuzz_TwoUsersAreIndependent(uint256,uint256,uint256) (runs: 1000, μ: 95541, ~: 96999)
[PASS] test_Deposit_AccumulatesAcrossCalls() (gas: 53519)
[PASS] test_Deposit_CreditsSenderAndHoldsEth() (gas: 47125)
[PASS] test_Deposit_EmitsDeposited() (gas: 44238)
[PASS] test_Deposit_TracksUsersSeparately() (gas: 81781)
[PASS] test_Reentrancy_AttackReverts() (gas: 331382)
[PASS] test_Reentrancy_AttackerGetsOnlyOwnDeposit() (gas: 588625)
[PASS] test_RevertWhen_DepositIsZero() (gas: 11126)
[PASS] test_RevertWhen_PlainEthSent() (gas: 20779)
[PASS] test_RevertWhen_ReceiverRejectsEth() (gas: 227063)
[PASS] test_RevertWhen_UnknownFunctionCalled() (gas: 19676)
[PASS] test_RevertWhen_WithdrawExceedsBalance() (gas: 45053)
[PASS] test_RevertWhen_WithdrawIsZero() (gas: 43651)
[PASS] test_RevertWhen_WithdrawWithoutDeposit() (gas: 49030)
[PASS] test_Withdraw_DoesNotTouchOtherUsers() (gas: 70600)
[PASS] test_Withdraw_EmitsWithdrawn() (gas: 40126)
[PASS] test_Withdraw_Full() (gas: 41424)
[PASS] test_Withdraw_Partial() (gas: 56983)
Suite result: ok. 21 passed; 0 failed; 0 skipped

Ran 3 tests for test/SimpleStaking.invariant.t.sol:SimpleStakingInvariantTest
[PASS] invariant_BalancesMatchExpected() (runs: 256, calls: 16384, reverts: 0)
[PASS] invariant_ContractBalanceEqualsSumOfBalances() (runs: 256, calls: 16384, reverts: 0)
[PASS] invariant_HeldEqualsDepositedMinusWithdrawn() (runs: 256, calls: 16384, reverts: 0)
Suite result: ok. 3 passed; 0 failed; 0 skipped

Ran 3 test suites: 25 tests passed, 0 failed, 0 skipped (25 total tests)
```

CI uses the `ci` profile, which raises fuzz runs to 5000.

### Coverage

`forge coverage --no-match-coverage "(test|script)"`:

```text
╭-----------------------+-----------------+-----------------+---------------+---------------╮
| File                  | % Lines         | % Statements    | % Branches    | % Funcs       |
+===========================================================================================+
| src/SimpleStaking.sol | 100.00% (16/16) | 100.00% (17/17) | 100.00% (4/4) | 100.00% (4/4) |
|-----------------------+-----------------+-----------------+---------------+---------------|
| Total                 | 100.00% (16/16) | 100.00% (17/17) | 100.00% (4/4) | 100.00% (4/4) |
╰-----------------------+-----------------+-----------------+---------------+---------------╯
```

Full coverage shows that every line and branch is executed by a test. It does not prove the contract is free of bugs.

## Build and test

Requires [Foundry](https://book.getfoundry.sh/getting-started/installation).

```bash
git clone --recurse-submodules https://github.com/Alhanafy01/SimpleStaking.git
cd SimpleStaking
# if you cloned without --recurse-submodules:
git submodule update --init --recursive

forge fmt --check
forge build
forge test -vv
forge coverage --no-match-coverage "(test|script)"
```

GitHub Actions (`.github/workflows/test.yml`) runs `forge fmt --check`, `forge build --sizes` and `forge test -vv` on every push and pull request.

## Deploy to a testnet

The contract has no constructor arguments. `script/Deploy.s.sol` deploys it and prints the address. The script does not read a private key; you choose the signer on the command line.

1. Create a `.env` file from the example (it is git-ignored, never commit it):

   ```bash
   cp .env.example .env
   ```

   Fill in `SEPOLIA_RPC_URL` (from any RPC provider) and, if you want the source verified on Etherscan, `ETHERSCAN_API_KEY`.

2. Import a funded testnet key into Foundry's encrypted keystore (recommended over keeping a raw key in a file):

   ```bash
   cast wallet import deployer --interactive
   ```

3. Load the environment and do a dry run (no transaction is sent without `--broadcast`):

   ```bash
   source .env
   forge script script/Deploy.s.sol:Deploy --rpc-url "$SEPOLIA_RPC_URL" --account deployer
   ```

4. Deploy and verify:

   ```bash
   forge script script/Deploy.s.sol:Deploy --rpc-url "$SEPOLIA_RPC_URL" --account deployer \
     --broadcast --verify --etherscan-api-key "$ETHERSCAN_API_KEY"
   ```

The deployed address is printed and saved under `broadcast/`. This repository does not list a deployed address yet.

## Limitations

- **No rewards.** Despite the name, "staking" here only means locking ETH in the contract. Depositors earn nothing and there is no lock-up period.
- **Forced ETH is not tracked.** `receive()` rejects normal transfers, but ETH can still be forced into any contract (for example by `selfdestruct` from another contract, or by naming it as a validator fee recipient). Such ETH is not credited to anyone and cannot be withdrawn, so `contractBalance()` can then be larger than the sum of all balances. It can never be smaller.
- **Not audited.** This is a learning and portfolio project. It has been tested as described above but has not had an external security review. Do not use it to hold real funds.
- **No upgradeability.** The contract cannot be changed after deployment. This is intentional for a contract this size.

## License

The source files carry `SPDX-License-Identifier: UNLICENSED`.

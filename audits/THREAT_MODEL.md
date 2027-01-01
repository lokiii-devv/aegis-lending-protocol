# Aegis Lending — Threat Model (MVP)

**Status:** design-stage threat model; not an audit  
**Scope:** one isolated market with native ETH collateral and one 18-decimal ERC20 debt asset.

## Assets

- ETH collateral held by the market.
- Debt-token liquidity held by the market.
- Correct borrower debt and collateral accounting.
- Integrity of the configured price oracle.

## Trust assumptions

- The configured ERC20 is a standard, non-rebasing, non-fee-on-transfer 18-decimal token.
- The oracle returns a correctly normalized debt-token-per-ETH price and enforces freshness/validity.
- The market is deployed with sensible risk parameters.
- The MVP has no privileged configuration function, pause guardian, or upgrade mechanism.

## Main invariants

1. Borrowed debt cannot exceed the configured LTV value of the borrower's collateral at the price used for the transaction.
2. A withdrawal cannot leave a borrower above the liquidation threshold.
3. Liquidation is only available for an unhealthy account.
4. A liquidation repays no more than the close factor, outstanding debt, or debt value supported by seized collateral.
5. External callbacks cannot re-enter state-changing market operations.
6. Token-transfer failures revert accounting changes atomically.

## Threats requiring validation

| Threat | Mitigation in MVP | Residual work |
|---|---|---|
| Reentrancy via ETH receiver | OpenZeppelin ReentrancyGuard; state updates precede native payout | Regression test verifies a reentrant receiver cannot withdraw twice; broader callback variants still need testing |
| Stale/invalid price | Delegated to configured IPriceOracle | Deploy and test exact adapter/feed configuration |
| Fee-on-transfer / rebasing debt token | Exact-transfer balance-delta checks reject non-exact transfers | Borrow and repay regressions verify fee-on-transfer rejection and rollback; rebasing and malicious `balanceOf` behavior remain unsupported |
| Liquidation rounding | Floor-rounded collateral seizure, caps on repay | Boundary regression test exists; broader property tests still required |
| Oracle manipulation | None beyond adapter validity | Analyze feed market quality, heartbeat, sequencer and governance |
| Bad initial parameters | Constructor validation | Economic calibration / risk review |
| Market insolvency / liquidity shortage | Transfers revert when liquidity unavailable | Add utilization, reserves, bad-debt handling and market simulations |

## Explicit non-goals

This MVP has no interest accrual, supply-share accounting, rate model, reserve factor, liquidation auction, bad-debt socialization, governance, pause system, or multi-asset market factory. It is a learning prototype, not a deployable lending product.

## Test plan

- Boundary and revert tests for every risk parameter.
- Fuzz loan-to-value and liquidation rounding.
- Invariant tests for collateral/debt solvency and no debt creation on failed transfer.
- Fee-on-transfer ERC20 borrow/repay rejection and atomic rollback tests.
- Rejecting ETH receiver rollback test and reentrant receiver nested-withdrawal test.
- Additional malicious-token and receiver variants beyond the current regression fixtures.
- Oracle stale, zero, negative, future timestamp, decimal normalization, and sequencer uptime/grace-period tests.
- Economic simulation under gap moves and absent liquidators.

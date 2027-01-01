# Aegis V2 accounting and risk-control design (research specification)

**Status:** accounting design for the separate research contract `src/AegisMarketV2.sol`. The original `AegisMarket` MVP remains unchanged. Implementation details and limitations are tracked in [V2_IMPLEMENTATION.md](V2_IMPLEMENTATION.md). Neither contract is approved for real assets.

## Why a separate V2 is required

The current market tracks borrower debt and ETH collateral, but does not track lender claims. Adding an interest rate to the current debt mapping without matching supplier accounting would create liabilities with no defined ownership or withdrawal rules. V2 therefore needs a new accounting model and a new contract version rather than a storage-layout or behavior patch to the MVP.

## Proposed V2 accounting model

1. **Supplier shares:** deposits mint shares against net supplier assets. Withdrawals burn shares at the same exchange rate. Share math must use full-precision arithmetic and explicitly define rounding direction.
2. **Debt shares / borrow index:** borrower debt is represented by scaled debt shares multiplied by a monotonically increasing borrow index. Accrual must be lazy but deterministic; every state-changing debt operation first updates the index.
3. **Rate model:** utilization is debt divided by available supplier liquidity plus debt. Use a kinked utilization curve with immutable or timelocked parameters. Bound maximum per-second rate and maximum elapsed accrual interval; define what happens after a long inactivity period.
4. **Reserve accounting:** a configured fraction of interest is allocated to protocol reserves. Reserve assets remain part of total assets but are excluded from supplier exchange-rate growth.
5. **Bad debt:** liquidation shortfall first consumes reserves. Any uncovered loss reduces supplier net asset value pro rata. The accounting must never report a fully backed share price after assets have been written off.
6. **Emergency controls:** a narrowly scoped guardian may pause new borrowing and collateral withdrawals; repayment and collateral supply remain available. Unpause requires a timelock/governance path. Guardian rotation and compromised-key recovery must be specified.
7. **Liquidation:** define partial-close limits, collateral seizure rounding, dust handling, bad-debt recognition, and behavior when the oracle is unavailable. Liquidation must never create a negative reserve or supplier asset balance.

## Required invariants

- Total supplier shares equal the sum of account shares.
- Supplier assets plus reserves reconcile to cash plus conservatively valued receivables, less recognized bad debt.
- Borrower aggregate debt equals debt shares multiplied by the borrow index within a documented rounding tolerance.
- Interest accrual is monotonic in time and cannot overflow or exceed configured bounds.
- Supplier withdrawals cannot exceed cash available, even when the market is solvent on paper.
- Reserve balances never underflow; reserve losses are applied before supplier NAV losses.
- Pausing blocks only the documented risk-increasing actions; repay and collateral supply remain possible.
- No external token/native transfer occurs before accounting effects are finalized and protected against reentrancy.

## Parameter and failure-mode validation

Before implementation, select and justify: kink utilization, base/slope rates, reserve factor, maximum rate, accrual time cap, LTV, liquidation threshold, close factor, bonus, oracle heartbeat, and emergency role/timelock. Stress at least: utilization 0%, kink, 100%; long inactivity; oracle gap; correlated collateral crash; thin liquidation liquidity; simultaneous withdrawals; reserve exhaustion; and integer-rounding dust.

## Implementation gates

- Build a new V2 contract and migration plan; do not silently change the MVP's accounting semantics.
- Add unit, fuzz, invariant, and differential tests for all invariants above.
- Add adversarial ERC20 and rejecting/reentrant receiver tests.
- Run Slither and review every suppression.
- Independently review the exact release commit and deployment configuration.
- Do not deploy or accept real assets until all gates pass.

## Current status

This specification is not implementation or an audit. The MVP remains a research prototype with no interest accrual, supplier share accounting, reserves, bad-debt resolution, or emergency guardian.

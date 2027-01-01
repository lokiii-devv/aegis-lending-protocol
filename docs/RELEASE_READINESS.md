# Release-readiness and residual-risk register

**Classification:** internal research MVP. Not a production lending protocol, independent audit, or financial product.

## Current implemented scope

- One ETH-collateral / 18-decimal ERC20-debt market.
- LTV-based borrowing, health-checked withdrawals, repayment, and permissionless partial liquidation.
- Close-factor and collateral-bonus caps.
- Chainlink-compatible price adapter with positive-answer, round-completeness, timestamp, freshness, decimal-normalization, and optional L2 sequencer checks.
- Reentrancy protection and exact-transfer debt-token balance-delta checks.
- Debt-free collateral withdrawals do not require a healthy oracle; debt-bearing withdrawals still require a valid price.
- Tests cover liquidation rounding, oracle outage behavior, fee-on-transfer token rejection, exact repayment rejection, failed ETH payout rollback, and blocked reentrant withdrawal.

## Separate V2 research implementation

AegisMarketV2 is now implemented as a separate contract in src/AegisMarketV2.sol. It adds supplier shares, indexed debt and bounded interest accrual, reserve claims and protected reserve cash, reserve-first bad-debt write-off after collateral exhaustion, and guardian pause / owner recovery controls. Its implementation notes and known limitations are in V2_IMPLEMENTATION.md; preliminary repository-internal security notes are in ../audits/V2_PRELIMINARY_SECURITY_NOTES.md.

This does not change the original MVP and does not make either contract production-ready. V2 now has three-supplier/three-borrower stateful accounting invariants, utilization-curve boundary tests, liquidation collateral-safety fuzzing, and V2-specific callback/token/receiver adversarial tests. Parameter/economic validation, fuller NAV and reserve-lifecycle invariants, timelock governance, and an independent third-party audit of the exact release commit remain open.

## Required assumptions

- The debt token is a reviewed, non-rebasing, non-fee-on-transfer, standard 18-decimal ERC20.
- The price feed returns debt-token units per ETH after the adapter's normalization convention.
- Feed identity, denomination, heartbeat, decimals, chain support, and sequencer configuration are selected and verified by the deployment operator.
- The market has no privileged configuration path or upgrade mechanism.

## Residual risks and product gaps (original MVP)

| Area | Current state | Required work before any real-asset use |
|---|---|---|
| Supplier accounting | Liquidity is transferred to the market; no supplier shares | Design deposit/withdraw share accounting and fairness properties |
| Interest / utilization | No accrual or rate model | Specify accrual math, rate model, rounding and time-step invariants |
| Reserves / bad debt | No reserves or insolvency resolution | Design reserve factor, loss allocation, and bad-debt handling |
| Liquidation liveness | Permissionless partial liquidation only | Model price gaps, close-factor limits, liquidity and unavailable liquidators |
| Oracle economics | Adapter validates response shape and freshness only | Verify exact asset/quote feed, heartbeat, sequencer, governance and market quality |
| Token integration | Exact-transfer standard token only | Maintain explicit asset policy; add adversarial token and integration review |
| Emergency operations | No pause guardian or recovery governance | Threat-model authorization, timelocks, incident response and unpause criteria |
| Economic calibration | Constructor bounds only | Calibrate LTV, threshold, bonus and close factor against stress scenarios |
| Independent review | Not obtained | Obtain third-party audit tied to exact release commit |

## Test and automation evidence

The security-hardening pipeline runs build, Foundry tests, gas report, Slither, and a narrow Slither severity gate. PR #4 added regression coverage for debt-free withdrawal during oracle outage and continued oracle enforcement for debt-bearing withdrawals. Additional adversarial regressions cover fee-on-transfer debt-token rejection on borrow and repay, atomic rollback when a collateral recipient rejects ETH, and a reentrant receiver attempting a nested withdrawal. The PR branch CI run #53148574106 passed 27 tests with 0 failures, gas reporting, Slither, and the severity gate.

A passing unit/invariant/fuzz suite and static-analysis gate are valuable engineering evidence. They do not prove economic solvency, oracle suitability, absence of vulnerabilities, or production readiness. Confirm the current commit's CI run before treating these results as release evidence.

## Release gates

- [x] Document a narrow single-market MVP and supported token assumptions.
- [x] Validate oracle response shape, freshness, decimals, and optional sequencer recovery.
- [x] Apply exact-transfer balance-delta checks to debt-token transfers.
- [x] Test withdrawal behavior during oracle outage for debt-free and debt-bearing accounts.
- [x] Add adversarial regression coverage for non-exact ERC20 transfers and failed ETH payouts.
- [ ] Design and test supplier share accounting and interest accrual.
- [ ] Design reserve, bad-debt, emergency pause/recovery and governance controls.
- [ ] Perform market/parameter stress simulations for price gaps and liquidation unavailability.
- [ ] Verify the exact production oracle feed configuration and all deployment parameters.
- [ ] Obtain an independent third-party security review of the exact release commit.
- [ ] Deployment and interactive testnet demonstration (tracked separately and intentionally not performed in this work).

## Go/no-go statement

This codebase is suitable as a research portfolio demonstrating a narrow lending-market implementation, oracle adapter, liquidation arithmetic, Foundry testing, CI, and risk documentation. It is **not suitable for real deposits, borrowing, or mainnet use** in its current form.

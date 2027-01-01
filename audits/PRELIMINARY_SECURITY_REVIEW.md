# Aegis Lending — Preliminary Internal Security Review

**Review type:** repository-internal code review and test-evidence summary  
**Review date:** 2027-01-01  
**Status:** preliminary; not an independent audit, certification, or production approval  
**Scope:** `src/AegisMarket.sol`, `src/oracles/ChainlinkPriceOracle.sol`, `src/interfaces/IPriceOracle.sol`, `src/testnet/TestnetPriceOracle.sol`, and the current Foundry tests  
**Excluded:** suitability of any particular live feed, external feed governance, deployment key management, token-specific behavior beyond stated assumptions, full economic simulations, and unreviewed future code.

## Scope restriction after V2 implementation

This internal review covers the original AegisMarket MVP and oracle adapter only. It does **not** review or audit the new AegisMarketV2 contract. V2 has separate preliminary internal security notes in [V2_PRELIMINARY_SECURITY_NOTES.md](V2_PRELIMINARY_SECURITY_NOTES.md); those notes are not an independent audit either. Do not treat any historical CI or review evidence for the MVP as evidence that V2 is audited or production-ready.

## Executive summary

Aegis is a single-market ETH-collateral / 18-decimal ERC20-debt research MVP. It implements collateral supply and withdrawal, LTV-constrained borrowing, repayment, and partial liquidations with a close factor and collateral bonus. It uses OpenZeppelin SafeERC20, ReentrancyGuard, and full-precision Math.mulDiv.

A Chainlink-compatible adapter now validates positive answers, round completeness, timestamps, freshness, decimal normalization, and optionally L2 sequencer status and recovery grace period. The exact feed address, quote denomination, heartbeat, and chain-specific configuration remain deployment responsibilities.

The implementation is deliberately narrower than a production lending system. It has no supplier share accounting, interest accrual, utilization/rate model, reserve factor, bad-debt socialization, auction, governance, pause guardian, keeper, or multi-market factory. Liquidity is provisioned by transferring debt tokens to the market outside the contract.

## Findings

### AEGIS-001 — Oracle feed suitability remains a configuration and governance risk

- **Severity:** High if configured with an unsuitable feed; configuration-dependent.
- **Location:** `src/oracles/ChainlinkPriceOracle.sol` and deployment configuration.
- **Status:** Adapter controls implemented and unit-tested; exact live feed configuration is not validated.
- **Controls:** positive answer, complete round, non-zero timestamps, max-age check, future timestamp rejection, 18-decimal normalization, sequencer round validation, sequencer-down rejection, and recovery grace period.
- **Residual risk:** a valid response from the wrong asset, quote denomination, chain, or heartbeat can still cause unsafe collateral valuation. A compromised upstream feed is outside this adapter's control.
- **Required validation:** pin and document the exact feed configuration, verify it against authoritative deployment data, test on a fork, and model price gaps and unavailable liquidators.

### AEGIS-002 — No bad-debt resolution or insolvency backstop

- **Severity:** High product/economic risk; intentionally out of scope.
- **Location:** market-wide design.
- **Observation:** liquidations are capped by the close factor and available collateral. There is no reserve fund, debt write-off, auction, insurance, or socialization mechanism.
- **Impact:** a sharp price gap, unavailable liquidators, or insufficient collateral can leave residual debt unsupported by collateral.
- **Mitigation:** design and simulate a bad-debt process, reserve accounting, liquidation incentives, and emergency controls before real-asset use.
- **Status:** open design item; not implemented in this MVP.

### AEGIS-003 — Standard-token behavior is assumed

- **Severity:** Medium integration risk.
- **Location:** constructor and ERC20 transfer paths.
- **Observation:** constructor enforces 18 decimals. The market deliberately supports exact-transfer tokens only.
- **Controls:** _safeTransferExact and _safeTransferFromExact compare both market and counterparty balance deltas and revert with UnsupportedTokenBehavior when the transfer is not exact.
- **Regression evidence:** test_FeeOnTransferDebtTokenBorrowRevertsAndRollsBack and test_FeeOnTransferRepaymentRevertsAndRollsBackDebt verify rejection and atomic rollback.
- **Residual risk:** rebasing, callback-heavy, malicious balanceOf, or other unusual ERC20 behavior is not generally supported or proven safe.
- **Status:** fee-on-transfer handling is fail-closed for tested paths; use only a reviewed standard token and retain the explicit MVP token assumption.

### AEGIS-004 — Double-ceiling liquidation rounding could exceed collateral by one wei

- **Severity:** Low; rounding-boundary issue.
- **Location:** `AegisMarket.liquidate()`, collateral conversion and bonus calculation.
- **Root cause:** rounding up during both debt-to-collateral conversion and bonus application could make the final seizure one wei greater than the borrower's remaining collateral at an exact collateral-cap boundary.
- **Impact:** the liquidation could revert instead of completing at that boundary.
- **Fix:** collateral conversion and bonus application now round down. This avoids over-seizure and can leave a one-wei remainder.
- **Regression evidence:** `test_LiquidationRoundingNeverSeizesMoreThanCollateral` verifies the edge case. It remains covered by the current 27-test suite.
- **Status:** fixed in the reviewed code; broader property testing remains recommended.

## Positive observations

- State-changing entrypoints are protected by ReentrancyGuard.
- Withdrawal reduces collateral accounting before the external ETH call; a failed transfer reverts atomically.
- Debt and collateral state are updated before liquidation's external calls.
- Borrow and withdrawal checks use configured LTV and liquidation-threshold ratios.
- Liquidation is limited by outstanding debt, close factor, and collateral-supported repayment.
- The Chainlink adapter rejects stale/future/incomplete price rounds and supports optional sequencer outage protection.
- A reentrant ETH receiver test confirms a nested withdrawal is blocked by ReentrancyGuard.
- A rejecting ETH receiver test confirms a failed payout reverts collateral-accounting changes atomically.
- Fee-on-transfer borrow and repayment attempts are rejected with state and token balances rolled back.

## CI and static-analysis evidence

GitHub Actions [run #53148806860](https://github.com/lokiii-devv/aegis-lending-protocol/actions/runs/53148806860) completed successfully on the merged main-branch commit. Solidity 0.8.26 build, Foundry tests, gas reporting, Slither, the severity gate, and JSON artifact upload passed.

The suite reported **27 passed, 0 failed** across four suites: three token-behavior tests, ten Chainlink adapter tests, thirteen market tests, and one handler-driven invariant. The invariant completed **256 runs and 128,000 handler calls with zero reverts**. The market suite includes fee-on-transfer borrow/repay rejection, failed ETH payout rollback, and blocked nested withdrawal from a reentrant receiver.

Slither analyzed 18 contracts with 102 detectors and reported nine result entries across four detector categories. The narrow `reentrancy-balance` results concern pre/post balance snapshots in the two exact-transfer helpers; those helpers are only called by `nonReentrant` borrow/repay/liquidate entrypoints, and the severity gate's allowlist is limited to those helpers. Other reports concern expected timestamp comparisons, upstream pragma ranges, and native ETH payout calls. The severity gate passed. See [SLITHER_TRIAGE.md](SLITHER_TRIAGE.md) for exact detector triage.

This is automated CI/static-analysis evidence for the recorded commit only. It is not an independent audit, formal verification, or production approval.

This is automated CI/static-analysis evidence for the recorded commit only. It is not an independent audit, formal verification, or production approval.

## Required before any production deployment

1. Validate the exact production feed addresses, denomination, heartbeat, and L2 sequencer configuration.
2. Extend adversarial token and receiver coverage beyond the current fee-on-transfer and ETH callback regression cases; expand liquidation property/invariant tests.
3. Design supplier accounting, interest, reserves, bad debt, pause/recovery, governance, and liquidation economics.
4. Run Slither and a broader test suite; triage all findings.
5. Obtain an independent external audit of the exact release commit and publish the signed report.
6. Deploy to testnet, verify bytecode and configuration, and publish transaction/explorer references.
7. Re-audit material changes before mainnet use.

## Disclaimer

This is a limited internal review, not a third-party smart-contract audit, formal verification, financial advice, or guarantee that the protocol is free from vulnerabilities. Do not use the MVP with real assets.

# Aegis Lending — Preliminary Internal Security Review

**Review type:** repository-internal code review and test-evidence summary  
**Review date:** 2027-01-01  
**Status:** preliminary; not an independent audit, certification, or production approval  
**Scope:** `src/AegisMarket.sol`, `src/oracles/ChainlinkPriceOracle.sol`, `src/interfaces/IPriceOracle.sol`, `src/testnet/TestnetPriceOracle.sol`, and the current Foundry tests  
**Excluded:** suitability of any particular live feed, external feed governance, deployment key management, token-specific behavior beyond stated assumptions, full economic simulations, and unreviewed future code.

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
- **Observation:** constructor enforces 18 decimals, but the market does not support fee-on-transfer, rebasing, callback-heavy, or malicious ERC20 semantics.
- **Impact:** actual token balances may diverge from internal debt accounting or unexpected token behavior may disrupt market operations.
- **Mitigation:** only permit a reviewed standard ERC20; for an extensible production system, define an asset allowlist and token-behavior policy, and test adversarial token mocks.
- **Status:** explicit MVP assumption.

### AEGIS-004 — Double-ceiling liquidation rounding could exceed collateral by one wei

- **Severity:** Low; rounding-boundary issue.
- **Location:** `AegisMarket.liquidate()`, collateral conversion and bonus calculation.
- **Root cause:** rounding up during both debt-to-collateral conversion and bonus application could make the final seizure one wei greater than the borrower's remaining collateral at an exact collateral-cap boundary.
- **Impact:** the liquidation could revert instead of completing at that boundary.
- **Fix:** collateral conversion and bonus application now round down. This avoids over-seizure and can leave a one-wei remainder.
- **Regression evidence:** `test_LiquidationRoundingNeverSeizesMoreThanCollateral` verifies the edge case. The updated contract and test passed CI run #49.
- **Status:** fixed in the reviewed code; broader property testing remains recommended.

## Positive observations

- State-changing entrypoints are protected by ReentrancyGuard.
- Withdrawal reduces collateral accounting before the external ETH call; a failed transfer reverts atomically.
- Debt and collateral state are updated before liquidation's external calls.
- Borrow and withdrawal checks use configured LTV and liquidation-threshold ratios.
- Liquidation is limited by outstanding debt, close factor, and collateral-supported repayment.
- The Chainlink adapter rejects stale/future/incomplete price rounds and supports optional sequencer outage protection.

## CI and static-analysis evidence

GitHub Actions [run #49](https://github.com/lokiii-devv/aegis-lending-protocol/actions/runs/53113838429) completed successfully on 2027-01-01 for commit `7b5ea719120b56e822cdef3666ca100f3b358547`. Solidity 0.8.26 compilation, build, unit/fuzz/invariant tests, gas reporting, Slither, and JSON artifact upload passed.

The tests reported **16 passed, 0 failed**: eight Chainlink adapter tests, seven market tests, and one handler-driven invariant with **256 invariant runs, 128,000 handler calls, and zero reverts**.

Slither analyzed 18 contracts and reported six results. The triage records the timestamp checks as expected for oracle freshness and sequencer grace-period validation, low-level ETH payout calls as intentional and state-guarded, the OpenZeppelin pragma range difference, and the sequencer round metadata handling. See [SLITHER_TRIAGE.md](SLITHER_TRIAGE.md) for the exact detector-level triage.

This is automated CI/static-analysis evidence for the recorded commit only. It is not an independent audit, formal verification, or production approval.

## Required before any production deployment

1. Validate the exact production feed addresses, denomination, heartbeat, and L2 sequencer configuration.
2. Add adversarial-token, malicious-recipient, and broader liquidation property/invariant tests.
3. Design supplier accounting, interest, reserves, bad debt, pause/recovery, governance, and liquidation economics.
4. Run Slither and a broader test suite; triage all findings.
5. Obtain an independent external audit of the exact release commit and publish the signed report.
6. Deploy to testnet, verify bytecode and configuration, and publish transaction/explorer references.
7. Re-audit material changes before mainnet use.

## Disclaimer

This is a limited internal review, not a third-party smart-contract audit, formal verification, financial advice, or guarantee that the protocol is free from vulnerabilities. Do not use the MVP with real assets.

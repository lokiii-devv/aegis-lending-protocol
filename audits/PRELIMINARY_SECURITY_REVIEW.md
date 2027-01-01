# Aegis Lending — Preliminary Internal Security Review

**Review type:** repository-internal code review and test-evidence summary  
**Review date:** 2027-01-01  
**Status:** preliminary; not an independent audit, certification, or production approval  
**Scope:** `src/AegisMarket.sol`, `src/interfaces/IPriceOracle.sol`, and the current Foundry test suite  
**Excluded:** external oracle implementation quality, the testnet-only mock oracle, deployment key management, ERC20 token-specific behavior, economic simulations, and unreviewed future code.

## Executive summary

The reviewed MVP is a single-market ETH-collateral / 18-decimal ERC20 debt contract. It implements collateral supply and withdrawal, LTV-constrained borrowing, repayment, and partial liquidations with a close factor and collateral bonus. It uses OpenZeppelin SafeERC20, ReentrancyGuard, and full-precision Math.mulDiv.

The implementation is deliberately narrower than a production lending system. It has no supplier share accounting, interest accrual, utilization/rate model, reserve factor, bad-debt socialization, auction, governance, pause guardian, keeper, or multi-market factory. Liquidity is provisioned by transferring debt tokens to the market outside the contract. The production price source must independently guarantee a correctly scaled and fresh price.

## Findings\n\n### AEGIS-001 — Oracle adapter validates data shape but cannot prove feed suitability\n\n- **Severity:** High if configured with an unsuitable feed; configuration-dependent.\n- **Location:** `src/oracles/ChainlinkPriceOracle.sol`\n- **Status:** New adapter implementation with unit tests; not independently reviewed.\n- **Controls:** positive answer, complete round, non-zero timestamps, max-age check, future timestamp rejection, 18-decimal normalization, and optional sequencer-down/grace-period checks.\n- **Residual risk:** feed address, denomination, heartbeat, deviation characteristics, sequencer feed, and chain-specific assumptions must be validated for each deployment. A valid response from the wrong feed can still cause incorrect collateral valuation.\n- **Required validation:** pin and document the exact feed configuration, test against the selected feed on a fork, and model price gaps and unavailable liquidators.\n and residual risks

### AEGIS-001 — Oracle validity and asset suitability are external trust assumptions

- **Severity:** High architectural risk for any real-asset deployment; not a demonstrated exploit in the market contract.
- **Location:** `IPriceOracle.getPrice()`, `AegisMarket._readPrice()`.
- **Observation:** the market checks that the returned price is non-zero, but does not itself validate feed freshness, round completeness, asset identity, heartbeat, or sequencer status.
- **Impact:** a stale, misconfigured, manipulated, or incorrectly scaled oracle could cause unsafe borrowing or liquidation decisions.
- **Mitigation:** production oracle adapter must enforce round and timestamp validity, exact units/decimals, per-chain/per-asset feed mapping, and chain-specific sequencer safeguards where applicable. Pin and test the precise deployed oracle address and feed. The included mutable test oracle is testnet-only and must never be used for real assets.
- **Status:** open deployment prerequisite.

### AEGIS-002 — No bad-debt resolution or insolvency backstop

- **Severity:** High product/economic risk; functionality is intentionally out of scope.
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
- **Mitigation:** only permit a reviewed standard ERC20; for an extensible production system, define an asset allowlist and token-behavior policy, and test against adversarial token mocks.
- **Status:** explicit MVP assumption.

### AEGIS-004 — Liquidation rounding can make very small edge positions non-liquidatable

- **Severity:** Low / rounding edge case requiring additional property testing.
- **Location:** `liquidate()`, calculation of `collateralRepayLimit`, `baseCollateral`, and `seized`.
- **Observation:** the repayment cap uses floor rounding and the collateral seizure uses ceiling rounding in two stages. At extreme dust boundaries, the calculated seizure may exceed remaining collateral and revert.
- **Impact:** a very small or near-empty position may require dust handling or may not be liquidatable through this path.
- **Mitigation:** add exhaustive fuzz/invariant tests across decimals, price magnitudes, and dust balances; consider a single full-precision seizure formula with explicitly documented rounding and dust policy.
- **Status:** requires additional test coverage.

## Positive observations

- State-changing entrypoints are protected by ReentrancyGuard.
- Withdrawal reduces collateral accounting before the external ETH call; a failed transfer reverts atomically.
- Debt state updates precede token transfer calls; failed ERC20 transfers revert the complete transaction.
- Borrow and withdrawal checks use configured LTV and liquidation-threshold ratios.
- Liquidation is limited by outstanding debt, close factor, and collateral-supported repayment.

## CI and static-analysis evidence

GitHub Actions run **#27** for commit `6dde225ca4142ed69ecfa170ccb9160e22554c94` completed successfully on 2027-01-01. Formatting, build, Solidity 0.8.26 compilation, unit/fuzz tests, the gas-report step, Slither, and JSON artifact upload all passed.

The tests reported **7 passed, 0 failed**: six unit/fuzz tests plus `invariant_DebtNeverExceedsLiquidationThresholdValue` with **256 invariant runs, 128,000 handler calls, and zero reverts**.

Workflow: https://github.com/lokiii-devv/aegis-lending-protocol/actions/runs/53026950155

Slither completed and reported **three detector results**: two Informational `low-level-calls` notices for native ETH transfers in withdrawal/liquidation and one Informational dependency pragma-range notice. No High or Medium impact detector result was reported. The native calls occur after state updates and are behind ReentrancyGuard; see [SLITHER_TRIAGE.md](SLITHER_TRIAGE.md).

This is automated CI/static-analysis evidence for the recorded commit only. It is not an independent audit, formal verification, or production approval.

## Required before any production deployment

1. Implement and independently validate a production oracle adapter and deployment configuration.
2. Add property/invariant tests for liquidation rounding, debt/collateral accounting, malicious tokens, and callback behavior.
3. Design supplier accounting, interest, reserves, bad debt, pause/recovery, governance, and liquidation economics.
4. Run Slither and a broader test suite; triage all findings.
5. Obtain an independent external audit of the exact release commit and publish the signed report.
6. Deploy to testnet, verify bytecode and configuration, and publish transaction/explorer references.
7. Re-audit material changes before mainnet use.

## Disclaimer

This is a limited internal review, not a third-party smart-contract audit, formal verification, financial advice, or guarantee that the protocol is free from vulnerabilities. Do not use the MVP with real assets.

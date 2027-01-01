# Aegis Lending Protocol

A Solidity lending portfolio containing an original collateralized-lending MVP and a separate V2 research implementation with supplier shares, indexed interest, reserves, and bad-debt accounting.

> **Status:** separate V2 research contract implemented. Main-branch GitHub Actions [run #53158878000](https://github.com/lokiii-devv/aegis-lending-protocol/actions/runs/53158878000) passed build, **54 Foundry tests**, gas report, V2 accounting model, Slither, and the severity gate. This is internal engineering evidence, not an independent audit. No deployment is claimed.

## Implemented scope

- Single isolated ETH-collateral / 18-decimal ERC20-debt market.
- Collateral supply and health-checked withdrawal.
- Debt-free collateral withdrawal does not depend on an available oracle; debt-bearing withdrawals still require a valid health check.
- Borrow limits from configurable LTV and liquidation-threshold basis points.
- Repayment and permissionless partial liquidation.
- Configurable close factor and liquidation bonus, with collateral-value cap.
- Reentrancy protection, SafeERC20 transfers, and full-precision Math.mulDiv calculations.
- Exact debt-token balance-delta checks on borrow, repay, and liquidation paths. Fee-on-transfer and rebasing tokens are not supported.
- Read-only Chainlink-compatible price adapter with positive-answer, round-completeness, freshness, timestamp, and decimal-normalization checks.
- Optional L2 sequencer-uptime feed validation and recovery grace period.
- Liquidation seizure rounds down to avoid exceeding borrower collateral at dust boundaries.

The MVP intentionally has **no interest accrual, supplier share accounting, reserve accounting, bad-debt socialization, liquidation auction, governance, pause guardian, keeper, or multi-market factory**. It is not suitable for real deposits or borrowing.

## Architecture

```mermaid
flowchart TD
  U[Borrower / Liquidator] --> M[AegisMarket]
  M --> T[ERC20 Debt Token]
  M --> O[IPriceOracle]
  O --> A[ChainlinkPriceOracle]
  A --> F[Configured Price Feed]
  A --> S[Optional Sequencer Feed]
  M --> E[ETH Collateral Accounting]
```

## Stack

- Solidity 0.8.26
- Foundry
- OpenZeppelin Contracts 5.0.2 (SafeERC20, ReentrancyGuard, Math)
- Base Sepolia deployment workflow (not executed)

## Build and test

```bash
forge install foundry-rs/forge-std --no-commit
forge install OpenZeppelin/openzeppelin-contracts@v5.0.2 --no-commit
forge build --sizes
forge test -vvv
forge test --gas-report
```

**Verified merged-main CI:** [run #53158878000](https://github.com/lokiii-devv/aegis-lending-protocol/actions/runs/53158878000) reported **54 passed / 0 failed** across six Foundry suites. The V2 suite contributes 25 tests, including utilization-curve boundary behavior, fuzzed liquidation collateral-safety, interest/reserve accounting, reserve-first bad-debt write-off, callback-token reentrancy rejection, failed/reentrant ETH receiver behavior, fee-token rollback, and three-supplier/three-borrower handler-driven accounting invariants. Build, gas report, V2 Python model, Slither and the severity gate passed. This CI result is engineering evidence, not an independent audit or proof of economic solvency.

## Oracle integration and assumptions

`src/oracles/ChainlinkPriceOracle.sol` implements a read-only Chainlink AggregatorV3 adapter. For L2 deployments, configure the chain's sequencer uptime feed and a non-zero recovery grace period; otherwise pass the zero address and zero grace period. Feed address, heartbeat, decimals, quote denomination, chain support, and risk parameters must be independently verified before use. Unit tests use mocks and do not prove a specific live feed is suitable.

The debt token must be a reviewed, standard, exact-transfer, 18-decimal ERC20. The market does not support fee-on-transfer, rebasing, callback-heavy, or malicious token semantics.

## V2 implementation (separate research contract)

A separate implementation now exists in [src/AegisMarketV2.sol](src/AegisMarketV2.sol). It adds non-transferable supplier shares, indexed borrower debt, a kinked utilization-rate model, bounded interest accrual, reserve claims and protected reserve cash, reserve-first bad-debt write-off after collateral exhaustion, and guardian pause / owner recovery controls.

- [V2 implementation notes](docs/V2_IMPLEMENTATION.md)
- [V2 accounting design](docs/V2_ACCOUNTING_DESIGN.md)
- [V2 Foundry tests](test/AegisMarketV2.t.sol)
- [V2 preliminary internal security notes](audits/V2_PRELIMINARY_SECURITY_NOTES.md)

V2 is a separate contract, not an upgrade or migration of the MVP. Its parameters are immutable, supplier shares are non-transferable, and it has no timelock, reserve withdrawal/recapitalization, liquidation auction, or independent audit. The test suite is project-authored engineering evidence only. Do not use either contract for real assets or mainnet deployment.

## Security and release documentation

- [Preliminary internal security review](audits/PRELIMINARY_SECURITY_REVIEW.md)
- [Slither static-analysis triage](audits/SLITHER_TRIAGE.md)
- [Threat model](audits/THREAT_MODEL.md)
- [Independent review scope](audits/EXTERNAL_REVIEW_SCOPE.md)
- [Release-readiness and residual-risk register](docs/RELEASE_READINESS.md)

These are internal engineering documents, not an independent audit. The residual-risk register identifies product-design work that must precede any real-asset deployment.

## Base Sepolia demo deployment

**Not performed.** The manual workflow is documented in [deployment/base-sepolia.md](deployment/base-sepolia.md), with a [deployment evidence template](deployment/RECORD_TEMPLATE.md). It deploys a mock USD token, a mutable testnet-only oracle, and the market with demo parameters. It is **not** a production asset or production oracle deployment. The deployment and interactive on-chain demonstration are intentionally left pending.

## License

MIT

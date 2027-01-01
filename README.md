# Aegis Lending Protocol

A Solidity lending-market MVP exploring collateralized borrowing, price-aware risk controls, and permissionless partial liquidations.

> **Status:** research MVP. GitHub Actions [run #57](https://github.com/lokiii-devv/aegis-lending-protocol/actions/runs/53114104721) passed compilation, 18 unit/fuzz/invariant tests, gas reporting, Slither, and artifact upload. No independent audit or on-chain deployment is claimed.

## Implemented scope

- Single isolated ETH-collateral / 18-decimal ERC20-debt market.
- Collateral supply and health-checked withdrawal.
- Borrow limits from configurable LTV and liquidation-threshold basis points.
- Repayment and permissionless partial liquidation.
- Configurable close factor and liquidation bonus, with collateral-value cap.
- Reentrancy protection, SafeERC20 transfers, and full-precision Math.mulDiv calculations.
- Read-only Chainlink-compatible price adapter with positive-answer, round-completeness, freshness, timestamp, and decimal-normalization checks.
- Optional L2 sequencer-uptime feed validation and recovery grace period.
- Liquidation seizure rounds down to avoid exceeding borrower collateral at dust boundaries.

The MVP intentionally has **no interest accrual, reserve accounting, bad-debt socialization, liquidation auction, governance, pause guardian, keeper, or multi-market factory**.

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
- Base Sepolia testnet demonstration workflow

## Build and test

```bash
forge install foundry-rs/forge-std --no-commit
forge install OpenZeppelin/openzeppelin-contracts@v5.0.2 --no-commit
forge build --sizes
forge test -vvv
forge test --gas-report
```

The latest passing run reported **18 tests passed, 0 failed**:
- 10 Chainlink adapter tests, including stale/future/incomplete rounds and sequencer down/grace-period behavior.
- 7 market tests, including LTV boundaries, repayment, withdrawal health, liquidation bonus/close factor, fuzzed borrowing, and a collateral-rounding boundary regression.
- 1 handler-driven invariant with 256 runs and 128,000 handler calls, with zero reverts.

[Latest passing CI run #57](https://github.com/lokiii-devv/aegis-lending-protocol/actions/runs/53114104721) also completed gas reporting and Slither, and uploaded the JSON artifact. The CI performs a non-mutating whitespace/patch check; it does not claim a strict formatter gate.

## Oracle integration

`src/oracles/ChainlinkPriceOracle.sol` implements a read-only Chainlink AggregatorV3 adapter. For L2 deployments, configure the chain's sequencer uptime feed and a non-zero recovery grace period; otherwise pass the zero address and zero grace period. Feed address, heartbeat, decimals, quote denomination, chain support, and risk parameters must be independently verified before use. Unit tests use mocks and do not prove a specific live feed is suitable.

## Security review

- [Preliminary internal security review](audits/PRELIMINARY_SECURITY_REVIEW.md)
- [Slither static-analysis triage](audits/SLITHER_TRIAGE.md)
- [Threat model](audits/THREAT_MODEL.md)
- [Independent review scope](audits/EXTERNAL_REVIEW_SCOPE.md)

These are internal engineering documents, not an independent audit. The project still lacks supplier share accounting, interest, reserves, bad-debt handling, governance, and emergency controls.

## Base Sepolia demo deployment

See [deployment/base-sepolia.md](deployment/base-sepolia.md) and [the deployment evidence template](deployment/RECORD_TEMPLATE.md). The workflow deploys a mock USD token, a mutable testnet-only oracle, and the market with demo parameters. It is **not** a production asset or production oracle deployment.

The manual workflow requires repository secrets `BASE_SEPOLIA_RPC_URL` and `TESTNET_DEPLOYER_PRIVATE_KEY`. A prior deployment attempt failed because the deployer had **zero Base Sepolia ETH**. The workflow now checks the deployer balance before attempting deployment. Fund a fresh test-only wallet with at least 0.001 Base Sepolia ETH before rerunning. No on-chain deployment address or transaction hash is published yet.

## License

MIT

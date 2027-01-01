# Aegis Lending Protocol

A Solidity lending-market MVP exploring collateralized borrowing, price-aware risk controls, and permissionless partial liquidations.

> **Status:** implemented research MVP. GitHub Actions run [#27](https://github.com/lokiii-devv/aegis-lending-protocol/actions/runs/53026950155) passed formatting, build, 7 unit/fuzz/invariant tests, gas reporting, and Slither artifact upload. No independent audit or on-chain deployment is claimed.

## Implemented scope

- Single isolated ETH-collateral / 18-decimal ERC20-debt market.
- Collateral supply and health-checked withdrawal.
- Borrow limits from configurable LTV and liquidation-threshold basis points.
- Repayment and permissionless partial liquidation.
- Configurable close factor and liquidation bonus, with collateral-value cap.
- Reentrancy protection, SafeERC20 transfers, and full-precision Math.mulDiv calculations.
- Oracle interface requiring an 18-decimal debt-token-per-ETH price.
- Read-only Chainlink-compatible adapter with positive-answer, round-completeness, freshness, timestamp, decimal-normalization, and optional L2 sequencer-uptime/grace-period checks.

The MVP intentionally has **no interest accrual, reserve accounting, bad-debt socialization, liquidation auction, governance, pause guardian, keeper, or multi-market factory**.

## Architecture

```mermaid
flowchart TD
  U[Borrower / Liquidator] --> M[AegisMarket]
  M --> T[ERC20 Debt Token]
  M --> O[IPriceOracle]
  O --> A[Oracle Adapter / Testnet Oracle]
  M --> E[ETH Collateral Accounting]
```

## Stack

- Solidity 0.8.26
- Foundry
- OpenZeppelin Contracts 5.0.2 (SafeERC20, ReentrancyGuard, Math)
- Base Sepolia testnet deployment script

## Build and test

```bash
forge install foundry-rs/forge-std --no-commit
forge install OpenZeppelin/openzeppelin-contracts@v5.0.2 --no-commit
forge fmt
forge build --sizes
forge test -vvv
forge test --gas-report
```

Tests cover borrowing at the LTV boundary, over-borrow rejection, repayment, unhealthy-withdrawal rejection, liquidation close-factor/bonus behavior, and fuzzed borrowing over bounded collateral amounts. A handler-driven invariant test also exercises sequences of supply, borrow, repay, and withdraw, and asserts debt remains within the liquidation-threshold value.

GitHub Actions [run #27](https://github.com/lokiii-devv/aegis-lending-protocol/actions/runs/53026950155) passed formatting, compilation, unit/fuzz/invariant tests, gas reporting, Slither, and JSON artifact upload. It reported **7 tests passed, 0 failed**, including an invariant with 256 runs and 128,000 handler calls (zero reverts). Slither reported three results, all Informational; details are in [the triage](audits/SLITHER_TRIAGE.md).

## Oracle integration\n\n`src/oracles/ChainlinkPriceOracle.sol` implements a read-only Chainlink AggregatorV3 adapter. For L2 deployments, configure the chain's sequencer uptime feed and a non-zero recovery grace period; otherwise pass the zero address and zero grace period. Feed address, heartbeat, decimals, quote denomination, chain support, and risk parameters must be independently verified before use. Unit tests use mocks and do not prove a specific live feed is suitable.\n\n## Security review

- [Preliminary internal security review](audits/PRELIMINARY_SECURITY_REVIEW.md)
- [Slither static-analysis triage](audits/SLITHER_TRIAGE.md)
- [Threat model](audits/THREAT_MODEL.md)
- The review identifies oracle trust, bad-debt handling, token assumptions, and liquidation-rounding risks. It is not an independent audit.
- Key remaining risks include oracle selection/quality, price gaps, liquidation liquidity, non-standard ERC20s, and the absence of a bad-debt mechanism.

## Base Sepolia demo deployment

A manual deployment workflow is provided in [deployment/base-sepolia.md](deployment/base-sepolia.md). It deploys a mock USD token, a mutable testnet-only oracle, and the market with demo parameters. It is **not** a production asset or production oracle deployment.

The manual workflow requires repository secrets BASE_SEPOLIA_RPC_URL and TESTNET_DEPLOYER_PRIVATE_KEY. Do not use a mainnet key. No deployment address or transaction hash is published yet.

## License

MIT

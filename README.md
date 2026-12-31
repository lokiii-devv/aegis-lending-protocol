# Aegis Lending Protocol

An isolated-market lending protocol research implementation for Solidity, focused on collateralized borrowing, oracle-aware risk controls, liquidation incentives, and keeper-driven risk operations.

> **Status:** Initial scaffold. Not audited. Not deployed. Do not use with real assets.

## Design goals

- Isolated markets so risk in one collateral/loan pair does not automatically contaminate another.
- Explicit accounting for supplied assets, debt shares, accrued interest, and protocol reserves.
- Conservative health-factor checks on borrow and withdrawal.
- Permissionless liquidation with bounded close factors and configurable incentives.
- Keeper interfaces for monitoring and simulating liquidation opportunities.
- Property-based and invariant testing before any testnet deployment.

## Architecture

```mermaid
flowchart TD
  U[Users] --> C[Market Controller]
  C --> V[Market Vault]
  C --> O[Oracle Adapter]
  C --> R[Risk Engine]
  K[Keeper / Simulator] --> C
  R --> L[Liquidation Engine]
  L --> V
  O --> R
```

## Planned stack

- Solidity 0.8.26, Foundry, OpenZeppelin Contracts 5.x
- TypeScript keeper and simulation tooling
- Chainlink-compatible oracle adapter interface
- Base Sepolia as the intended testnet target (not yet deployed)

Exact dependency versions and compiler settings will be pinned with implementation.

## Core flows

1. **Supply:** user deposits an asset into an isolated market and receives accounting shares.
2. **Borrow:** controller checks oracle freshness, collateral value, borrow factor, and post-borrow health.
3. **Repay:** debt shares are burned against the payer's funds.
4. **Withdraw:** controller verifies remaining collateral still satisfies risk limits.
5. **Liquidate:** eligible position is repaid in exchange for collateral plus a bounded incentive.
6. **Keeper:** off-chain monitoring estimates account health and submits eligible liquidation transactions.

## Security model and open questions

- Oracle adapters must reject stale, zero, or malformed prices; production deployments need asset-specific feed configuration.
- Interest accrual must be bounded and tested across long idle periods and utilization extremes.
- Rounding must never create withdrawable value or erase debt.
- Reentrancy, token callbacks, fee-on-transfer tokens, pausing, and admin key compromise are explicit threat-model items.
- A reverse-Dutch liquidation auction is a research extension, not part of the initial minimal core. Its price curve and termination conditions require separate economic analysis.

## Development

Prerequisites: Foundry (forge, cast, anvil).

```bash
forge install
forge build
forge test -vvv
forge test --match-path 'test/invariant/*' -vvv
forge snapshot
```

Commands become executable as the corresponding contracts, tests, and configuration are added.

## Verification and deployment

No test coverage, gas figures, audit status, or deployment addresses are claimed at this stage. Future CI will run formatting, build, unit/fuzz/invariant tests, gas snapshots, and Slither. Testnet deployment details will be recorded only after a deployment is actually performed.

## License

MIT

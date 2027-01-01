# Slither Static-Analysis Triage — Aegis

**Tool:** Slither 0.11.6 via GitHub Actions  
**Run:** [#53148806860 — main-branch static-analysis pipeline](https://github.com/lokiii-devv/aegis-lending-protocol/actions/runs/53148806860)  
**Artifact:** `slither-static-analysis` (JSON)  
**Scope:** repository contracts, dependencies excluded  
**Status:** automated static scan and internal triage; not an independent audit.

## Scan summary

The latest verified scan analyzed 18 contracts with 102 detectors and reported nine result entries across four detector categories.

| Detector | Triage |
|---|---|
| `reentrancy-balance` — exact-transfer helper balance snapshots | The two exact-transfer helpers perform ERC20 external calls between before/after balance reads. They are only reached through `nonReentrant` borrow, repay, and liquidate entrypoints. The CI allowlist is limited to these two helper locations; any new unguarded call path requires re-triage. |
|---|---|
| `timestamp` — price freshness and sequencer grace-period comparisons | Expected use: block time is required to reject future-dated/stale feed rounds and enforce sequencer recovery grace period. It is not used for randomness or reward scheduling. |
| `pragma` — OpenZeppelin `^0.8.20` versus project `0.8.26` | Dependency pragma range differs from the pinned project compiler. CI compiles with Solidity 0.8.26. |
| `low-level-calls` — ETH payouts in withdrawal and liquidation | Native ETH transfers require recipient callbacks. Accounting is updated before calls and both entrypoints are protected by ReentrancyGuard; transfer failure reverts atomically. |

The previous `unused-return` result on sequencer round metadata is no longer present in run #57: the adapter now validates round ID, answered-in-round, update timestamp, and future timestamp before checking sequencer status.

The repository's Slither severity gate passed with no untriaged High/Medium finding after the narrow helper-specific allowlist. This does not establish absence of vulnerabilities. Slither does not validate feed suitability, liquidation economics, bad-debt behavior, or deployment configuration.

## Manual checks still required

- Validate the exact production feed identity, denomination, heartbeat, and chain-specific sequencer feed.
- Model bad debt and liquidation failure under price gaps and missing liquidity.
- Extend adversarial token and receiver coverage beyond the current fee-on-transfer and ETH payout/reentrancy regressions; expand liquidation property tests.
- Review all post-scan changes before release.

See [PRELIMINARY_SECURITY_REVIEW.md](PRELIMINARY_SECURITY_REVIEW.md), [THREAT_MODEL.md](THREAT_MODEL.md), and [EXTERNAL_REVIEW_SCOPE.md](EXTERNAL_REVIEW_SCOPE.md).

## Reproduction

```bash
python -m pip install --upgrade slither-analyzer
slither . --exclude-dependencies --fail-none --json slither-report.json
```


## Follow-up triage — exact-transfer balance checks

The current CI severity gate allowlists Slither's `reentrancy-balance` reports only when the finding is in `AegisMarket._safeTransferExact` or `AegisMarket._safeTransferFromExact`. These helpers are reached from the public `borrow`, `repay`, and `liquidate` entrypoints, each protected by the contract's shared OpenZeppelin `nonReentrant` guard. The allowlist is intentionally narrow and does not suppress other reentrancy findings. If a future call path reaches either helper without the guard, this triage must be revisited.


## V2 follow-up triage

V2 adds two exact-transfer balance-delta helpers. Slither's `reentrancy-balance` detector flags the before/after ERC20 balance snapshots even though every V2 call path is reached only from `nonReentrant` external entrypoints: deposit, redeem, borrow, repay, and liquidate. The severity gate adds an exact source-path/function-name allowlist for only `AegisMarketV2._safeTransferExact` and `AegisMarketV2._safeTransferFromExact`; it does not suppress other V2 reentrancy findings. Repay and liquidation also follow checks-effects-interactions by recording reserve cash before ERC20 transfer calls. V2 callback-token tests assert that a nested supplier redemption fails with OpenZeppelin's reentrancy-guard error.

The new V2 implementation also replaced flagged strict zero comparisons with positive-value guards where appropriate. Any additional High/Medium detector output remains blocking until it is fixed or separately and specifically justified. The gate is not a security proof and the V2 allowlist must be re-reviewed if helper call sites change.

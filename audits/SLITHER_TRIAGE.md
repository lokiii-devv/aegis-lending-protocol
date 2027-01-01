# Slither Static-Analysis Triage — Aegis

**Tool:** Slither 0.11.6 via GitHub Actions  
**Run:** [#64 — static-analysis pipeline](https://github.com/lokiii-devv/aegis-lending-protocol/actions/runs/53114377328)  
**Artifact:** `slither-static-analysis` (JSON)  
**Scope:** repository contracts, dependencies excluded  
**Status:** automated static scan and internal triage; not an independent audit.

## Scan summary

The latest scan analyzed 18 contracts and reported five result entries across three detector categories.

| Detector | Triage |
|---|---|
| `timestamp` — price freshness and sequencer grace-period comparisons | Expected use: block time is required to reject future-dated/stale feed rounds and enforce sequencer recovery grace period. It is not used for randomness or reward scheduling. |
| `pragma` — OpenZeppelin `^0.8.20` versus project `0.8.26` | Dependency pragma range differs from the pinned project compiler. CI compiles with Solidity 0.8.26. |
| `low-level-calls` — ETH payouts in withdrawal and liquidation | Native ETH transfers require recipient callbacks. Accounting is updated before calls and both entrypoints are protected by ReentrancyGuard; transfer failure reverts atomically. |

The previous `unused-return` result on sequencer round metadata is no longer present in run #57: the adapter now validates round ID, answered-in-round, update timestamp, and future timestamp before checking sequencer status.

The scan reported no High or Medium impact detector result. This does not establish absence of vulnerabilities. Slither does not validate feed suitability, liquidation economics, bad-debt behavior, or deployment configuration.

## Manual checks still required

- Validate the exact production feed identity, denomination, heartbeat, and chain-specific sequencer feed.
- Model bad debt and liquidation failure under price gaps and missing liquidity.
- Extend adversarial-token, malicious-recipient, and liquidation property tests.
- Review all post-scan changes before release.

See [PRELIMINARY_SECURITY_REVIEW.md](PRELIMINARY_SECURITY_REVIEW.md), [THREAT_MODEL.md](THREAT_MODEL.md), and [EXTERNAL_REVIEW_SCOPE.md](EXTERNAL_REVIEW_SCOPE.md).

## Reproduction

```bash
python -m pip install --upgrade slither-analyzer
slither . --exclude-dependencies --fail-none --json slither-report.json
```


## Follow-up triage — exact-transfer balance checks

The current CI severity gate allowlists Slither's `reentrancy-balance` reports only when the finding is in `AegisMarket._safeTransferExact` or `AegisMarket._safeTransferFromExact`. These helpers are reached from the public `borrow`, `repay`, and `liquidate` entrypoints, each protected by the contract's shared OpenZeppelin `nonReentrant` guard. The allowlist is intentionally narrow and does not suppress other reentrancy findings. If a future call path reaches either helper without the guard, this triage must be revisited.

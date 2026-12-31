# Slither Static-Analysis Triage — Aegis

**Tool:** Slither, run from GitHub Actions  
**Run:** [#27 — static-analysis pipeline](https://github.com/lokiii-devv/aegis-lending-protocol/actions/runs/53026950155)(https://github.com/lokiii-devv/aegis-lending-protocol/actions/runs/53026272878)  
**Artifact:** `slither-static-analysis` (JSON)  
**Scope:** repository contracts and testnet sources, with dependencies excluded  
**Status:** automated static scan; not an independent audit.

## Scan summary

Slither completed successfully and uploaded its JSON artifact. It reported three detector results:

| Detector | Impact | Triage |
|---|---|---|
| `low-level-calls` — `withdrawCollateral` | Informational | Expected native ETH payout. Collateral accounting is reduced before the recipient callback; the entrypoint is protected by ReentrancyGuard; transfer failure reverts atomically. |
| `low-level-calls` — `liquidate` | Informational | Expected native ETH collateral payout. Debt and collateral state are updated before the recipient callback; the entrypoint is protected by ReentrancyGuard; transfer failure reverts atomically. |
| `pragma` | Informational | OpenZeppelin imports allow ^0.8.20 while project source pins 0.8.26. CI compiles with Solidity 0.8.26. This is a dependency-pragma range notice, not evidence that the CI build used an older compiler. |

**No High or Medium impact detector result was reported in this scan.** This does not establish absence of vulnerabilities; Slither is static analysis and does not validate economic assumptions or runtime integration.

## Manual checks still required

- Validate production oracle feed identity, freshness, heartbeat, units, and chain-specific sequencer protections.
- Model bad debt and liquidation failure under price gaps and missing liquidity.
- Extend adversarial-token and liquidation-rounding tests.
- Review all post-scan changes before release.

See [PRELIMINARY_SECURITY_REVIEW.md](PRELIMINARY_SECURITY_REVIEW.md) and [THREAT_MODEL.md](THREAT_MODEL.md).

## Reproduction

```bash
python -m pip install --upgrade slither-analyzer
slither . --exclude-dependencies --fail-none --json slither-report.json
```

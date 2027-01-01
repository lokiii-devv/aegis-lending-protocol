# Independent Review Scope — Aegis Lending Protocol

**Status:** no independent audit has been completed or commissioned. This document is a reviewer brief, not an audit report.

## Review target

Review the exact commit supplied by the repository owner. Initial scope:

- `src/AegisMarket.sol`
- `src/oracles/ChainlinkPriceOracle.sol`
- `src/interfaces/IPriceOracle.sol`
- Related tests under `test/`
- Base Sepolia deployment scripts and configuration documentation

## Required focus areas

1. Borrow, repay, withdraw, and liquidation accounting invariants.
2. Liquidation close-factor and collateral-seizure rounding boundaries.
3. Oracle feed denomination, decimals, freshness, round validity, and optional sequencer uptime/grace-period behavior.
4. Oracle manipulation, price gaps, stale feeds, sequencer outages, and liquidator unavailability.
5. Reentrancy and malicious recipient/token behavior.
6. Token assumptions, market insolvency, bad debt, and lack of reserves or pause controls.
7. Deployment configuration, key management, and constructor parameter validation.

## Expected independent deliverables

- Reviewer identity and relevant experience.
- Exact commit hash and files reviewed.
- Methodology and tools/versions.
- Findings with severity, affected locations, impact, and reproducible proof of concept.
- Remediation recommendations and retest status.
- Explicit limitations and exclusions.
- Signed report or a verifiable public report URL.

Do not describe this repository's internal notes, CI, fuzzing, or Slither output as an independent audit. Re-review material changes made after the reviewed commit.

# Aegis Security Validation Plan

**Status:** Engineering validation plan — not an audit report.  
**Baseline reviewed:** `main` commit `fc8fa1d12ac4468e173c7ae3f4947a80370fca58` (2027-01-01).  
**Deployment status:** No on-chain deployment is evidenced by this document.

## Scope and trust assumptions

The current MVP is an isolated ETH-collateral / 18-decimal ERC20-debt market. It assumes a standard, non-rebasing, non-fee-on-transfer debt token. The Base Sepolia deployment configuration uses demo assets and a mutable mock oracle; it must not be represented as production oracle configuration.

## Required validation matrix

| Area | Scenario / property | Evidence to add |
|---|---|---|
| Accounting | Across arbitrary supply, borrow, repay and withdraw sequences, recorded debt and collateral remain internally consistent | Stateful invariant tests; assert solvency and no unauthorized balance reduction |
| Oracle | Price changes between actions; stale, future, incomplete and invalid rounds; decimals and sequencer recovery boundary | Stateful oracle handler plus boundary tests |
| Liquidation | Price gap, partial liquidation, max repay, dust, rounding boundaries and collateral exhaustion | Fuzz/property tests proving seized collateral never exceeds available collateral and debt reduction matches actual repayment |
| Token behavior | Fee-on-transfer, rebasing, callback-capable, false-return and reverting tokens | Explicit rejection/assumption tests; document supported token policy |
| ETH recipients | Reverting and reentrant recipient callbacks during withdrawal/liquidation | Atomic revert and reentrancy regression tests |
| Access control | Unauthorized configuration or privileged calls | Negative tests for every privileged entrypoint |
| L2 operation | Sequencer down, just recovered, and grace-period boundary | Tests at boundary timestamps and fail-closed assertions |
| Bad debt | Collateral gap or insufficient liquidator liquidity | Document unsupported state and prove no accounting corruption; design reserve/write-off policy before production |

## Production-readiness blockers

The README describes missing production features including interest accrual, reserves, bad-debt handling, auction/keeper operations, governance and emergency controls. These are protocol design gaps, not items that a successful unit-test run resolves. Do not deploy real user funds until they are designed, implemented, independently reviewed and operationally tested.

## Test and review workflow

1. Pin the exact commit and dependency versions for each review.
2. Add the tests above; record exact commands, compiler version, test count, fuzz runs and CI run URL.
3. Run static analysis and triage each detector; do not equate a clean scan with security.
4. Obtain an independent reviewer, disclose conflicts/compensation, and publish findings with severity, affected commit, reproduction, remediation and retest.
5. Deploy only the demo configuration to Base Sepolia after test-wallet funding; record chain ID, addresses, transaction hashes, constructor arguments, verified source and commit.
6. Keep mainnet disabled until independent review, remediation, operational controls and launch-readiness sign-off.

## Evidence log

- Latest previously checked CI: [run #67](https://github.com/lokiii-devv/aegis-lending-protocol/actions/runs/53114547689) — successful.
- Independent external audit: **not completed**.
- On-chain deployment: **not completed**.
- This plan is a forward-looking checklist, not proof that the listed tests or reviews have been performed.

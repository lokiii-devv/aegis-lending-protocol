# Aegis V2 — preliminary internal security notes

**Review type:** limited repository-internal review notes, not an independent audit.  
**Date:** 2027-01-01  
**Scope:** src/AegisMarketV2.sol and test/AegisMarketV2.t.sol on the V2 implementation branch.  
**Status:** research implementation; do not use with real assets.

## Intended security properties

- Supplier deposits mint shares against net assets; redemptions burn shares and cannot consume cash reserved for the protocol.
- Borrower debt is share-based and valued against a monotonically increasing borrow index.
- Interest accrual is bounded to 30-day steps, with ordinary state-changing accounting operations blocked while accrual remains behind.
- Reserve claims reduce supplier NAV when accrued. Collected reserve cash is withheld from borrower and supplier withdrawals.
- Liquidation is bounded by outstanding debt, close factor, and collateral-supported repayment.
- Bad debt can be written off only after collateral reaches zero; reserve claims absorb loss before the remainder reduces supplier NAV.
- Guardian can pause borrowing and withdrawals; guardian cannot unpause. Owner can unpause and rotate the guardian.
- Debt-token balance deltas must be exact, and state-changing token/ETH transfers are protected by ReentrancyGuard.

## Review observations and residual risks

### V2-001 — New accounting implementation requires independent review

- **Severity:** High until reviewed.
- **Observation:** Supplier share value, debt-share rounding, per-user principal tracking, interest-index accrual, protocol reserves, collected reserve cash, and bad-debt loss allocation interact.
- **Risk:** A rounding or state-reconciliation error could misstate lender NAV, reserve availability, borrower debt, or loss allocation.
- **Current controls:** Math.mulDiv, debt conversion rounding upward, exact-transfer checks, a 30-day accrual cap, unit/fuzz tests, explicit reserve-first write-off, and handler-driven reconciliation invariants across three supplier and three borrower actors.
- **Required work:** Expand NAV and reserve book/cash invariants across arbitrary account counts and all repayment/write-off sequences. Independently review state transitions and boundary rounding.

### V2-002 — No timelock or parameter governance

- **Severity:** High governance limitation.
- **Observation:** Risk and interest parameters are immutable; owner can rotate the guardian and transfer ownership, but there is no timelock or governed parameter update path.
- **Risk:** Initial deployment parameters are permanent for that instance; compromised owner/guardian control can pause operations or alter pause state through owner authority.
- **Required work:** Specify multisig ownership, timelock and incident governance before real assets. Do not add mutable risk parameters without a separate review.

### V2-003 — Reserve cash is intentionally locked

- **Severity:** Medium product limitation.
- **Observation:** There is no protocol reserve withdrawal, insurance, or recapitalization function. Collected reserve cash remains in the contract; reserve claims are consumed only by the bad-debt write-off.
- **Risk:** Protocol reserves cannot be operationally administered or used for any purpose other than accounting loss absorption in this version.
- **Required work:** Define custody, governance, reserve withdrawal limits, recapitalization and solvency reporting before production.

### V2-004 — Lazy accrual needs liveness monitoring

- **Severity:** Medium operational risk.
- **Observation:** Each accrueInterest call advances at most 30 days. Transactions that require full accrual revert while lastAccrual is behind.
- **Risk:** After extended inactivity, multiple permissionless catch-up transactions are needed before deposits, redemptions, borrowing, repayment, liquidation and collateral withdrawals can proceed.
- **Current control:** accrueInterest is permissionless and bounded.
- **Required work:** Add a keeper/monitoring runbook, test long-inactivity edge cases, and prove that rounding does not make accrual non-monotonic.

### V2-005 — Oracle and asset assumptions remain deployment-critical

- **Severity:** High if misconfigured.
- **Observation:** V2 trusts the configured IPriceOracle and exact-transfer 18-decimal debt token.
- **Risk:** Wrong feed denomination, stale custom oracle, sequencer failure, malicious token behavior, or unsupported asset mechanics can invalidate solvency assumptions.
- **Required work:** Verify the precise production feed and debt token on the target chain; run fork/integration tests and independent configuration review. Fee-on-transfer, rebasing and callback-heavy tokens are unsupported.

### V2-006 — Liquidation is not a complete market backstop

- **Severity:** High economic limitation.
- **Observation:** Partial liquidation has a close factor and collateral bonus. There is no auction, keeper incentive system, insurance fund, or socialized loss beyond reserve-first write-off.
- **Risk:** Price gaps, unavailable liquidators, or thin liquidity can leave collateral exhausted and supplier loss.
- **Required work:** Model liquidation liveness and price-gap cases with independent economic assumptions and market data; test dust and collateral exhaustion thoroughly.

## Test evidence

Main-branch GitHub Actions [run #53158878000](https://github.com/lokiii-devv/aegis-lending-protocol/actions/runs/53158878000) passed the Solidity build, **54 Foundry tests**, gas report, V2 accounting research model, Slither scan and severity gate. Slither analyzed 19 contracts with 102 detectors and reported 17 result entries; the gate passed with no untriaged High/Medium findings.

The V2 Foundry tests are project-authored and now include callback-token reentrancy, fee-on-transfer repayment rollback, rejecting/reentrant ETH receivers, bounded accrual, and handler-driven supplier/debt/reserve reconciliation invariants. The invariant handler now exercises three supplier and three borrower actors and checks aggregate share reconciliation, per-account principal/debt bounds, reserve backing and asset reconciliation. It is still a bounded handler model, not a proof for arbitrary account populations. These tests are not a substitute for an independent security review, formal verification, or economic solvency proof. Refer to the current exact commit's GitHub Actions run for the latest build, test, gas, and Slither results. Do not cite a failed or superseded run as a passing result.

## Release decision

**No-go for real assets or mainnet.** V2 is useful as a research portfolio implementation and a basis for independent review. It still requires invariant expansion, adversarial integration tests, economic validation, governance design, exact oracle verification, and an independent third-party audit of the exact release commit.

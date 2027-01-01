# Aegis V2 — implementation notes and current status

**Status:** separate research implementation, not an upgrade to AegisMarket and not production approved.  
**Contract:** src/AegisMarketV2.sol  
**Tests:** test/AegisMarketV2.t.sol

## What is implemented

### Supplier accounting

- deposit(assets) transfers exact-transfer debt tokens and mints non-transferable supplier shares against the current net asset value.
- redeem(shares) burns shares at the current net asset value, but can pay only cash above reserveCash.
- totalAssets() is market cash plus indexed debt less protocol reserve claims.
- Share conversion uses full-precision Math.mulDiv; deposits and redemptions round down and reject zero-share/zero-asset outcomes.

### Borrower accounting and interest

- Borrowers hold debt shares. debtOf(account) converts shares through a monotonically increasing borrowIndex, rounding debt upward.
- principalOwed separates original principal from accrued interest for reserve-cash bookkeeping.
- A kinked utilization curve uses base rate, slope 1, slope 2, and a kink. Rates are immutable constructor parameters, expressed as WAD-scaled per-second values.
- Accrual uses a multiplicative borrow-index update and allocates reserveFactorBps of newly accrued interest to protocol reserve claims.
- Each accrual call processes at most 30 days. After a longer idle period, callers must call accrueInterest() repeatedly until lastAccrual == block.timestamp; risk-increasing and share-accounting operations refuse to proceed while accrual is behind.
- Utilization uses debt over debt plus cash available after protecting collected reserve cash.

### Reserves and bad debt

- protocolReserves records reserve claims created by interest accrual.
- When accrued interest is actually repaid, its reserve share is marked as reserveCash. Supplier withdrawals and borrowing cannot consume that collected reserve cash.
- writeOffBadDebt(borrower) is permissionless only after the borrower's collateral is zero. It burns the borrower's remaining debt shares, consumes recorded reserve claims first, and records any residual supplier loss in uncoveredBadDebt.
- The contract does not provide a reserve withdrawal function, insurance fund, recapitalization process, or governance-controlled loss waterfall beyond this reserve-first write-off.

### Risk controls

- ETH collateral, oracle-valued LTV borrowing, health-checked collateral withdrawals, close-factor liquidations, and collateral-bonus caps.
- Guardian can pause borrowing and withdrawals; only owner can unpause. Repayment, collateral supply, deposits, liquidations, and bad-debt recognition remain available during a pause.
- Owner can rotate the guardian and transfer ownership.
- Debt-token transfers compare both market and counterparty balance deltas. Fee-on-transfer and rebasing assets are unsupported.
- Reentrancy protection applies to external state-changing asset-transfer paths.

## Important implementation choices

- V2 is a new contract. There is no proxy, storage migration, automatic migration of MVP positions, or compatibility guarantee with the old AegisMarket.
- Supplier shares are non-transferable in this first version.
- Interest is accrued lazily when callers invoke an operation or accrueInterest; very long gaps require multiple public catch-up calls. This avoids one unbounded accrual loop in a user transaction.
- Interest rate parameters and risk parameters are immutable after deployment. There is no rate-model update or governance timelock.
- Reserve claims are accounting entries. Only the portion of accrued interest actually collected is placed in reserveCash; this cash remains locked in the contract in this version.

## Validation coverage

The V2 Foundry suite covers supplier deposits/redemptions, LTV enforcement, borrow/repay share accounting, interest-index monotonicity, reserve accrual and protection, second-supplier exchange-rate fairness, liquidation close-factor/bonus behavior, reserve-first bad-debt write-off, guardian pause/unpause authority, exact-transfer token rejection on deposit and repayment, ERC20 callback reentrancy rejection, rejecting/reentrant ETH receiver behavior, oracle outage behavior for debt-free collateral withdrawal, and bounded accrual catch-up. Handler-driven stateful invariants exercise three suppliers and three borrowers and check aggregate supplier-share reconciliation, aggregate borrower debt-share reconciliation, each borrower's principal/debt bound, reserve-cash backing, and total-asset reconciliation under generated deposit, borrow, repay, redeem, collateral-supply/withdrawal, and accrual sequences. Additional Foundry cases exercise the utilization curve at its base/kink/full-utilization boundaries and fuzz liquidation price/request combinations to assert collateral is never over-seized.

These are project-authored unit and fuzz tests. They do not constitute an independent audit, formal verification, economic solvency proof, live-oracle validation, or production readiness. The exact commit's GitHub Actions result must be checked before citing CI as passing.

## Remaining work before real assets

1. Expand invariants further to cover share NAV across arbitrary account counts and reserve recognition under every repayment/write-off sequence.
2. Independently review rate-index rounding, reserve recognition, debt-share rounding, liquidation dust boundaries, and write-off loss allocation.
3. Model utilization/rate parameter choices and liquidation liveness under reproducible market data and price-gap scenarios.
4. Specify a timelock/governance design, reserve management and recapitalization, and a migration policy before any production launch.
5. Obtain an independent third-party review of the exact release commit and independently verify the deployment configuration.

Do not use this research implementation for real deposits, borrowing, or mainnet deployment.

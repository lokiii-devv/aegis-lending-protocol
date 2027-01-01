# Deployment Evidence Record — Template

Copy this file to `deployment/base-sepolia-<date>.md` only after a successful broadcast and verification.

- Status: **NOT DEPLOYED**
- Network: Base Sepolia
- Chain ID: 84532
- Git commit:
- Compiler version:
- Foundry version:
- RPC provider (name only; never publish credentials):
- Deployer address:
- Deployment transaction hash:
- Deployment block:
- BaseScan transaction URL:

## Contract addresses

| Contract | Address | Verified source URL |
|---|---|---|
| TestnetDebtToken | | |
| TestnetPriceOracle | | |
| AegisMarket | | |

## Post-deployment checks

- [ ] Transaction receipts confirmed.
- [ ] Runtime bytecode exists at each address.
- [ ] Source verified against exact compiler/settings.
- [ ] Oracle owner and initial price checked.
- [ ] Market risk parameters read back.
- [ ] Market token liquidity checked.
- [ ] Supply, borrow, repay, withdrawal and liquidation smoke tests recorded.
- [ ] All transaction hashes and block numbers retained.

Do not fill this record with simulated addresses or local CREATE2 predictions. Keep private keys, RPC URLs, and secret values out of this file.

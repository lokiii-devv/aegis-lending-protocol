# Base Sepolia deployment — Aegis demo

This script deploys a complete **test-only** environment:

- `TestnetDebtToken`: 18-decimal mock USD asset; initial supply goes to deployer.
- `TestnetPriceOracle`: owner-controlled mock price, initialized to 2,000 debt tokens per ETH.
- `AegisMarket`: 75% LTV, 80% liquidation threshold, 5% liquidation bonus, and 50% close factor.
- The script funds the market with 1,000,000 mock debt tokens.

**This is a demonstration environment, not a real lending market.** The mock oracle is mutable by the deployer, the asset is worthless test collateral, and the lending MVP has no interest accrual, reserves, bad-debt process, admin pause, or independent audit.

## One-time setup

1. Create a fresh test-only EVM wallet. Do not reuse a mainnet wallet's private key.
2. Fund it with Base Sepolia ETH from a faucet.
3. Add the following GitHub Actions repository secrets to enable the manual deploy workflow:
   - `BASE_SEPOLIA_RPC_URL`: Base Sepolia RPC endpoint.
   - `TESTNET_DEPLOYER_PRIVATE_KEY`: private key for the fresh test-only wallet.

For local deployment, copy `.env.example` to `.env`, fill those values, and keep `.env` untracked.

## Deploy

The GitHub Actions workflow performs a preflight balance check. Fund the fresh deployer with at least 0.001 Base Sepolia ETH before starting the workflow; it will stop with a clear error if the balance is below this threshold.

```bash
forge install foundry-rs/forge-std --no-commit
forge install OpenZeppelin/openzeppelin-contracts@v5.0.2 --no-commit
forge test -vvv
source .env
forge script script/DeployBaseSepolia.s.sol:DeployAegisBaseSepolia \
  --rpc-url "$BASE_SEPOLIA_RPC_URL" --broadcast -vvvv
```

The script prints all three addresses. Read the transaction receipts and verify the deployed bytecode before publishing addresses. The broadcast record is written under `broadcast/84532/`.

## Post-deployment checklist

- Verify all addresses on BaseScan.
- Confirm the deployed oracle owner is the intended test wallet.
- Read back market risk parameters and token balances.
- Exercise supply, borrow, repay, withdrawal rejection, and liquidation using a separate test account.
- Add the chain ID, transaction hashes, block number, and explorer URLs to the deployment record.
- Never copy testnet addresses into production configuration.

After a successful broadcast, copy the details into [RECORD_TEMPLATE.md](RECORD_TEMPLATE.md). No deployment is claimed by this repository until an actual transaction has been broadcast and independently checked.

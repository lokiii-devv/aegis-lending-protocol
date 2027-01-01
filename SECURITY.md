# Security Policy

## Project status

Aegis is an experimental Solidity lending portfolio. The original market and the separate V2 research implementation are **not audited, not production-ready, and must not hold real user funds**. Passing automated tests and static-analysis gates is not a security guarantee.

## Supported review scope

Security reports are welcome for the contracts and scripts in this repository, including oracle validation, collateral/debt accounting, interest accrual, liquidation, reserve accounting, access control, and deployment tooling.

The `src/AegisMarketV2.sol` contract is a separate research implementation, not an upgrade or migration of the MVP. Do not assume the two implementations share the same properties.

## Reporting a vulnerability

Please do not publish an exploitable vulnerability in a public issue before maintainers have had a reasonable opportunity to investigate. Use GitHub's private vulnerability reporting / Security Advisories for this repository if that feature is available. Otherwise, contact the repository owner privately through GitHub.

Include:
- Affected commit or file and the relevant function.
- Preconditions and a clear impact statement.
- A minimal Foundry proof of concept or reproducible steps.
- Any proposed mitigation, if known.

Do not include real private keys, seed phrases, or personal information in a report.

## Response and disclosure

This is a volunteer research repository; no response-time SLA, bug bounty, or paid reward is offered. A report is not considered fixed until a remediation is merged and regression coverage is added. Coordinate public disclosure with maintainers where practical.

## Safe-use boundary

Do not deposit real assets, use this code for production lending, or rely on the internal review notes as an independent audit. Verify all external feeds, token semantics, parameters, and chain-specific assumptions independently before any future deployment.

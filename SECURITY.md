# Security Policy

## Scope
This repository contains smart contracts, Reactive automation logic, deployment scripts, and frontend code for a keeperless TWAMM architecture.

## Reporting
Please report vulnerabilities privately to:
- `ebukaegbunike@gmail.com`

Include:
- affected component and file path
- attack prerequisites
- impact assessment
- minimal reproduction steps

## Security Controls Implemented
- callback proxy sender checks
- ReactVM ID verification on callback first argument
- replay protection with nonces and callback digest tracking
- idempotent slice execution logic
- nonReentrant guards on execution entrypoints
- strict input bounds and order state checks

## Out of Scope
- underlying chain consensus assumptions
- third-party RPC provider downtime
- frontend hosting misconfigurations outside repo code

## Disclaimer
No system is attack-proof. Residual risks are documented in `spec.md` and `docs/security.md`.

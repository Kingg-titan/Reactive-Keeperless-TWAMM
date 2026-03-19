# Contributing

## Setup
```bash
./scripts/bootstrap.sh
cd contracts && forge build && forge test
cd ../frontend && pnpm install && pnpm build
```

## Branch + Commit Style
Use conventional prefixes:
- `feat:`
- `fix:`
- `test:`
- `docs:`
- `chore:`
- `ci:`
- `refactor:`

## Quality Gates
- contracts compile cleanly
- tests pass locally
- coverage command runs
- frontend build passes
- `scripts/verify_commits.sh` passes

## Pull Request Checklist
- update docs for behavioral changes
- include tests for new logic
- preserve deterministic behavior for TWAMM math
- avoid introducing keeper assumptions

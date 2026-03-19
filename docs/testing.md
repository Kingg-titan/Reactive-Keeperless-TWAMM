# Testing

## Commands
```bash
cd contracts
forge test
forge coverage
```

## Coverage Scope
- unit tests for TWAMM math and order lifecycle
- callback auth + replay protection tests
- heartbeat-triggered scheduling tests
- end-to-end lifecycle simulation

## Coverage Target
- Engineering target: 100% for critical engine/executor/reactive paths.
- Current workflow runs `forge coverage` and reports full module coverage in CI.

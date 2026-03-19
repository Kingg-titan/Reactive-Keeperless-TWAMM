# Demo

## One Command
```bash
./scripts/demo_script.sh
```

This runs six phases (plus runtime proof) and writes full logs + narrated tx URLs under:
- `artifacts/demo/<timestamp>/`

## End-to-End Workflow (Operator + User View)

### Phase 0: Preflight
- Validates required env vars.
- Confirms origin chain id and callback proxy code on Unichain Sepolia.
- Confirms Reactive chain connectivity (Lasna).

### Phase 1: Deterministic Local Proof
- Runs local end-to-end test: `testEndToEndLifecycleProgressesToCompletion`.
- Purpose: prove lifecycle logic before spending gas.

### Phase 2: Coverage + Fuzz Proof
- Runs full `forge coverage`.
- Enforces 100% line/statement/branch/function coverage for production contracts.
- Includes comprehensive fuzz suites for engine, executor, reactive cadence, and math bounds.

### Phase 3: Origin Deployment
- Deploy/reuse on Unichain Sepolia:
  - `TWAMMHook`
  - `TWAMMEngine`
  - `TWAMMExecutor`
  - `PingEmitter`
- Wires executor in engine.
- Prints tx URLs with narrations.

### Phase 4: Reactive Deployment + Subscription State
- Deploy/reuse `TWAMMReactive` on Lasna.
- Reads and prints:
  - `subscriptionsActive`
  - `pendingSubscriptions`
  - `subscriptionsBitmap`
- If pending subscriptions exist, runs activation retries.

### Phase 5: User Journey
- Broadcasts a real user flow:
  - Deploy demo tokenIn/tokenOut
  - Mint tokenIn
  - Approve engine
  - `createOrder(...)`
  - `ping(bytes32)` heartbeat
- Prints user tx URLs.
- Reads live on-chain snapshot:
  - `orderId`
  - `poolId`
  - `progressBps`
  - `dueAmountNow`

### Phase 5B: Reactive Runtime Proof (Lasna)
- Polls Lasna for Reactive-side runtime events tied to the demo `orderId` using RNK RPC (`rnk_getHeadNumber`, `rnk_getTransactions`, `rnk_getTransactionLogs`):
  - `OrderTracked(...)`
  - `ExecutionRequested(...)`
  - `Callback(...)`
- Appends a dedicated `Reactive Runtime Proof` table into `tx-urls.md`.
- Can run in strict mode:
  - `STRICT_REACTIVE_PROOF=1` fails the demo if no runtime Lasna evidence is found.

### Phase 6: Summary
- Writes final deployment addresses to `.env`.
- Emits canonical tx report markdown:
  - `artifacts/demo/<timestamp>/tx-urls.md`

## Current Demo Proof Set

- Latest run directory:
  - `artifacts/demo/20260319T164435Z/`
- Narrated tx report:
  - `artifacts/demo/20260319T164435Z/tx-urls.md`
- Curated published tx ledger:
  - [txid.md](txid.md)

# Reactive TWAMM Engine Specification

## Version
- `v0.1.0`
- Date: `2026-02-25`

## Goal
Build a keeperless, event-driven TWAMM execution engine integrated with Uniswap v4 hooks and Reactive callbacks.

## Scope
This spec defines:
- deterministic TWAMM order math
- Uniswap v4 hook integration constraints
- Reactive subscription + callback flow
- destination executor security model
- deployment/test architecture

## Context Sources
Primary references consumed from `/context`:
- Reactive docs and reactive-lib interfaces
- Reactive callback/authentication model (`IReactive`, `AbstractReactive`, `AbstractCallback`)
- Uniswap v4 hook model (`BaseHook`, hook permission bits, PoolManager-controlled hook entrypoints)

## Design Principles
- Event-driven execution only; no keeper dependency.
- Deterministic slice math from onchain timestamps.
- Idempotent callback processing.
- Explicit trust boundaries and replay protection.
- PoolManager-only hook entry execution inherited from `BaseHook`.

## System Architecture
```mermaid
flowchart LR
  U[User] -->|Create TWAMM order| E[TWAMMEngine]
  E -->|Order registered| H[TWAMMHook]
  PM[Uniswap v4 PoolManager] -->|beforeSwap / afterSwap| H
  H -->|Heartbeat telemetry event| R[TWAMMReactive]
  P[PingEmitter] -->|Ping heartbeat event| R
  R -->|react(LogRecord): due slice?| R
  R -->|emit Callback(chainId, executor, gas, payload)| RN[Reactive Network]
  RN -->|first payload arg overwritten with ReactVM ID| X[TWAMMExecutor]
  X -->|auth + replay check + execute slice| E
  E -->|SliceExecuted / OrderCompleted| H
```

## Lifecycle Sequence
```mermaid
sequenceDiagram
  participant User
  participant Engine as TWAMMEngine
  participant Hook as TWAMMHook
  participant Reactive as TWAMMReactive
  participant RN as Reactive Network
  participant Exec as TWAMMExecutor

  User->>Engine: createOrder(poolId, tokenIn, tokenOut, total, duration, interval)
  Engine-->>Hook: emit OrderRegistered telemetry
  Hook-->>Reactive: Heartbeat(poolId, ts, activeOrders)
  Reactive->>Reactive: isSliceDue(orderId, block.timestamp)
  Reactive-->>RN: Callback(destChain, executor, gas, payload)
  RN->>Exec: executeSlice(reactVmId, orderId, expectedNonce)
  Exec->>Exec: verify callback proxy + reactVmId
  Exec->>Engine: executeOrderSlice(orderId, expectedNonce, now)
  Engine-->>Hook: emit SliceExecuted telemetry
  alt order finished
    Engine-->>Hook: emit OrderCompleted
  end
```

## Component Interaction
```mermaid
flowchart TD
  subgraph Origin Chain
    PM[PoolManager]
    Hook[TWAMMHook]
    Engine[TWAMMEngine]
    Ping[PingEmitter]
  end

  subgraph Reactive Network
    RC[TWAMMReactive]
    SYS[System Contract\n0x..fffFfF]
  end

  subgraph Destination Chain
    Proxy[Callback Proxy]
    Exec[TWAMMExecutor]
  end

  PM --> Hook
  Hook -->|TWAMMHeartbeat| RC
  Ping -->|Ping| RC
  RC -->|subscribe(...)| SYS
  RC -->|Callback event| Proxy
  Proxy --> Exec
  Exec --> Engine
```

## Data Model

### `TWAMMOrder`
- `orderId`: unique order identifier
- `user`: order owner
- `poolId`: Uniswap v4 pool id
- `tokenIn`: sold token
- `tokenOut`: bought token
- `totalAmount`: total tokenIn committed
- `executedAmount`: cumulative tokenIn executed
- `startTime`: schedule start timestamp
- `endTime`: schedule end timestamp
- `sliceInterval`: minimum seconds between slices
- `lastExecutionTime`: last successful slice execution time
- `status`: enum (`None`, `Active`, `Cancelled`, `Completed`)

### `ExecutionState`
- `sliceNonce`: monotonic execution nonce for replay protection
- `lastCallbackHash`: last processed callback digest
- `lastCallbackTime`: last callback timestamp
- `totalSlicesExecuted`: total slices executed

## Event Model
Required emitted events:
- `OrderCreated`
- `OrderCancelled`
- `SliceExecuted`
- `OrderCompleted`

Additional telemetry:
- `TWAMMHeartbeat`
- `OrderTelemetry`
- `ExecutionRequested`

## TWAMM Math
Given:
- `A = totalAmount`
- `S = startTime`
- `E = endTime`
- `D = E - S`
- `t = min(block.timestamp, E)`
- `elapsed = t - S`

Target cumulative execution at time `t`:
- `targetExecuted(t) = floor(A * elapsed / D)`

Slice due amount:
- `due = targetExecuted(t) - executedAmount`
- clamp to `[0, remaining]`
- `remaining = A - executedAmount`

Interval gating:
- slice executes only if `block.timestamp >= lastExecutionTime + sliceInterval`
- executor can optionally process up to `maxSlicesPerHeartbeat` bounded by gas

Determinism:
- all computation is pure arithmetic on order state + current timestamp
- no offchain scheduler inputs are trusted

## Scheduling Model (Event-Driven)
Reactive is log-driven; strict periodic guarantees are not assumed.

Primary heartbeat:
- `TWAMMHook` emits heartbeat telemetry on swap path hooks
- `TWAMMReactive.react(LogRecord)` checks due slices

Backup heartbeat:
- `PingEmitter.ping(bytes32 poolId)` emits `Ping(...)`
- anyone can call ping; it is a permissionless log source
- execution still routed through Reactive callback + auth

## Uniswap v4 Integration Constraints
- Hook permissions encoded in hook address flags.
- Hook entrypoints are called by PoolManager only (enforced by `BaseHook.onlyPoolManager`).
- Uses canonical `PoolKey`, `PoolId`, `IPoolManager` types.
- Minimum implemented hook functions: `beforeSwap`, `afterSwap`.

## Reactive Contract Requirements
- Subscriptions created via system contract `subscribe(...)`.
- Processing entrypoint is `react(LogRecord)`.
- Callback emitted as `Callback(chainId, contract, gasLimit, payload)`.
- First callback argument is overwritten by Reactive with ReactVM ID.
- Executor validates callback proxy sender + expected ReactVM ID.

## Security Model

### Threats
- Forged callback attempts
- replayed callbacks
- double execution/idempotency failure
- timestamp racing / burst trigger abuse
- stale order execution after completion/cancellation
- reentrancy during execution path

### Controls
- callback sender allowlist (`callbackProxy` only)
- strict `reactVmId` check on first callback arg
- `sliceNonce` matching + monotonic increment
- callback hash dedupe
- status + expiry checks (`Active`, `now <= endTime`)
- nonReentrant guards for external execution entrypoints
- bounded slices per heartbeat to cap gas griefing

### Remaining Risks
- heartbeat scarcity in low-volume pools (mitigated by PingEmitter)
- timestamp manipulation within block-level bounds
- execution quality depends on destination swap adapter configuration

## Trust Model
Trusted:
- Uniswap PoolManager hook calling semantics
- Reactive callback proxy and payload overwrite behavior
- owner/operator roles for configuration parameters

Untrusted:
- arbitrary ping callers
- arbitrary external users/traders
- reordered event arrival under network conditions

## Deployment Topology
- Origin chain: Hook + Engine + PingEmitter
- Reactive chain: TWAMMReactive
- Destination chain: TWAMMExecutor

## Assumptions / TBD
- `/context/uniswap` content is represented by `/context/uniswap_docs/docs` in this repository.
- Pinned commit `3779387` maps to `uniswap/v4-periphery@3779387e5d296f39df543d23524b050f89a62917`; `v4-core` is pinned through that commit’s submodule SHA.
- Production swap execution adapter is modeled as interface-driven in this version; integrators can route through v4 router/periphery execution path per deployment policy.
- 100% coverage is a target enforced by development process; CI runs coverage reporting and can be hardened with explicit thresholds post-audit stabilization.

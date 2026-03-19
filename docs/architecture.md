# Architecture

## Origin → Reactive → Destination

```mermaid
flowchart LR
  subgraph Origin
    H[TWAMMHook]
    E[TWAMMEngine]
    P[PingEmitter]
  end

  subgraph Reactive
    R[TWAMMReactive]
  end

  subgraph Destination
    X[TWAMMExecutor]
  end

  H -->|Heartbeat log| R
  P -->|Ping log| R
  R -->|Callback| X
  X -->|executeOrderSlice| E
```

## TWAMM Lifecycle Sequence

```mermaid
sequenceDiagram
  participant User
  participant Engine as TWAMMEngine
  participant Hook as TWAMMHook
  participant Reactive as TWAMMReactive
  participant Executor as TWAMMExecutor

  User->>Engine: createOrder(...)
  Hook-->>Reactive: TWAMMHeartbeat / Ping heartbeat
  Reactive->>Reactive: check slice due by timestamp + interval
  Reactive-->>Executor: Callback payload (reactVmId overwritten by RN)
  Executor->>Engine: executeOrderSlice(orderId, nonce, maxAmount)
  Engine-->>Hook: SliceExecuted / OrderCompleted telemetry
```

## Component Interaction

```mermaid
flowchart TD
  PM[PoolManager] --> Hook[TWAMMHook]
  Hook --> Reactive[TWAMMReactive]
  Ping[PingEmitter] --> Reactive
  Reactive --> Executor[TWAMMExecutor]
  Executor --> Engine[TWAMMEngine]
```

## Notes
- Hook entrypoints are PoolManager-gated by BaseHook.
- Reactive callbacks overwrite the first argument with ReactVM ID.
- Executor verifies callback proxy sender and ReactVM identity.

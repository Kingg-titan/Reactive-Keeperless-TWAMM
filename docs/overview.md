# Overview

Reactive Keeperless TWAMM is a log-driven execution engine for slicing large swaps over time.

![Uniswap v4](../assets/uniswap-v4-mark.svg)
![Reactive](../assets/reactive-mark.svg)

## Key Properties
- deterministic linear execution schedule
- no dedicated keeper dependency
- callback-authenticated execution path
- explicit replay/idempotency controls

## Components
- `TWAMMEngine`: order state + deterministic slice math
- `TWAMMHook`: Uniswap v4 hook telemetry heartbeat
- `TWAMMReactive`: Reactive subscription + scheduling decision layer
- `TWAMMExecutor`: authenticated callback entrypoint for slice execution
- `PingEmitter`: backup permissionless heartbeat source

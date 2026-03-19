# TWAMM Model

## Deterministic Execution Function
For order amount `A` from `start=S` to `end=E`:

- `D = E - S`
- `t = min(block.timestamp, E)`
- `target = floor(A * (t - S) / D)`
- `slice = target - executed`

Slice is bounded to remaining amount and interval-gated by `sliceInterval`.

## Event-Driven Cadence
Reactive scheduling is log-driven, not strict cron.

Heartbeat sources:
1. `TWAMMHook` telemetry events on swap path hooks
2. `PingEmitter.Ping` as backup trigger for low-activity pools

On each heartbeat, Reactive checks due slices and emits bounded callbacks.

## Idempotency
Execution requires matching `sliceNonce` and active status; nonce increments on successful slice execution.

## Assumptions / TBD
- Heartbeat liveness depends on either pool activity or permissionless ping calls.
- Destination swap adapter strategy can be replaced per deployment without changing scheduling logic.

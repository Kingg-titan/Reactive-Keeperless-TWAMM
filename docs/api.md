# API

## Contracts
- `TWAMMEngine`
  - `createOrder(...)`
  - `cancelOrder(...)`
  - `executeOrderSlice(...)`
  - `getOrder(...)`
- `TWAMMHook`
  - `registerOrderHeartbeat(...)`
  - emits `TWAMMHeartbeat`
- `TWAMMReactive`
  - `react(LogRecord)`
  - emits `Callback`
- `TWAMMExecutor`
  - `executeSlice(address rvmId, bytes32 orderId, uint64 expectedNonce, uint256 maxAmountIn)`
  - first callback argument is expected to be overwritten by Reactive with ReactVM ID

## Events
- `OrderCreated`
- `OrderCancelled`
- `SliceExecuted`
- `OrderCompleted`
- `TWAMMHeartbeat`
- `ExecutionRequested`

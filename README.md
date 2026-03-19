# Reactive Keeperless TWAMM

**Built on Uniswap v4 × Reactive Network · Deployed on Unichain Sepolia × Reactive Lasna**

> A keeperless, event-driven TWAMM execution engine that slices large orders over time using Uniswap v4 hook telemetry plus Reactive callback orchestration.

![CI](https://img.shields.io/badge/CI-local%20checks-blue)
![Coverage](https://img.shields.io/badge/forge%20coverage-100%25-success)
![Solidity](https://img.shields.io/badge/Solidity-0.8.26-363636)
![Uniswap v4](https://img.shields.io/badge/Uniswap-v4-ff007a)
![Unichain Sepolia](https://img.shields.io/badge/Unichain-Sepolia-1f6feb)
![Reactive Network](https://img.shields.io/badge/Reactive-Network-0ea5e9)

## Integrations
<div align="left">
  <img src="assets/uniswap-v4-mark.svg" alt="Uniswap v4" width="28" height="28"/>
  <img src="assets/reactive-mark.svg" alt="Reactive Network" width="28" height="28"/>
</div>

## The Problem
Large swaps in a single transaction create concentrated price impact, expose intent early, and increase MEV extraction risk. Traditional automation models rely on keepers or bots, which introduces liveness dependency, trust assumptions, and operational failure modes.

For TWAMM-style execution, the main challenge is deterministic time slicing without offchain cron logic. If execution cadence depends on external actors, delayed or missing triggers break schedule guarantees and can leave orders partially executed longer than intended.

## The Solution
This system executes TWAMM orders with a deterministic, onchain schedule model and event-driven heartbeats:

- `TWAMMEngine` stores order state and computes due slices from elapsed time.
- `TWAMMHook` emits heartbeat telemetry from swap flow.
- `PingEmitter` provides a permissionless backup heartbeat log source for low-volume periods.
- `TWAMMReactive` subscribes to origin logs, tracks orders, and emits callback intents when slices are due.
- `TWAMMExecutor` validates callback authenticity and executes exactly one bounded slice per callback.

No dedicated keeper role is required.

## Core Invariants
- **Callback authenticity:** only the configured callback proxy can call executor entrypoint; optional ReactVM id allowlist is enforced in `TWAMMExecutor.executeSlice(address,bytes32,uint64,uint256)`.
- **Replay protection:** each callback hash is single-use via `processedCallbacks[callbackHash]` in `TWAMMExecutor`.
- **Monotonic slice nonce:** engine requires `expectedNonce == state.sliceNonce + 1` in `TWAMMEngine.executeOrderSlice(bytes32,uint64,uint256,uint256)`.
- **Interval and due-amount gating:** slices revert if interval is not elapsed or due amount is zero.

## Architecture
```mermaid
flowchart LR
  User[User]
  PM[Uniswap v4 PoolManager]
  Hook[TWAMMHook]
  Engine[TWAMMEngine]
  Ping[PingEmitter]
  Reactive[TWAMMReactive on Lasna]
  Executor[TWAMMExecutor]

  User -->|createOrder| Engine
  PM -->|swap hook calls| Hook
  Hook -->|TWAMMHeartbeat| Reactive
  Ping -->|Ping| Reactive
  Reactive -->|Callback payload| Executor
  Executor -->|executeOrderSlice| Engine
```

```mermaid
sequenceDiagram
  participant User
  participant Engine as TWAMMEngine
  participant Hook as TWAMMHook
  participant Reactive as TWAMMReactive
  participant Executor as TWAMMExecutor

  User->>Engine: createOrder(...)
  Engine-->>Reactive: OrderCreated log (via subscription)
  Hook-->>Reactive: TWAMMHeartbeat log
  Reactive->>Reactive: due check (timestamp + interval)
  Reactive-->>Executor: Callback(destChain, executor, gas, payload)
  Executor->>Engine: executeOrderSlice(orderId, nonce, now, maxAmount)
  Engine-->>Executor: amountIn, nextNonce, completed
```

## Repository Structure
```text
.
├── assets/
├── context/
├── contracts/
│   ├── src/
│   ├── script/
│   ├── test/
│   └── lib/
├── docs/
├── frontend/
├── reactive/
├── scripts/
├── shared/
├── README.md
└── spec.md
```

## Quick Start
```bash
# 1) Pin dependencies (Uniswap v4 periphery commit 3779387...)
./scripts/bootstrap.sh

# 2) Build + test + coverage
cd contracts
forge build
forge test
forge coverage

# 3) Build frontend
cd ../frontend
pnpm install
pnpm build

# 4) Verify dependency pin guard
cd ..
./scripts/check_uniswap_pin.sh
```

## Demo Commands
```bash
# Complete demo flow (local proof + live deploy/reuse + runtime proof)
./scripts/demo_script.sh

# Enforce Reactive runtime proof as hard gate
STRICT_REACTIVE_PROOF=1 ./scripts/demo_script.sh
```

## Deployed Contracts

### Unichain Sepolia (chainId 1301)

| Contract | Address |
|---|---|
| PoolManager | [0x00b036b58a818b1bc34d502d3fe730db729e62ac](https://sepolia.uniscan.xyz/address/0x00b036b58a818b1bc34d502d3fe730db729e62ac) |
| Callback Proxy | [0x9299472A6399Fd1027ebF067571Eb3e3D7837FC4](https://sepolia.uniscan.xyz/address/0x9299472A6399Fd1027ebF067571Eb3e3D7837FC4) |
| PositionManager | [0xf969aee60879c54baaed9f3ed26147db216fd664](https://sepolia.uniscan.xyz/address/0xf969aee60879c54baaed9f3ed26147db216fd664) |
| Quoter | [0x56dcd40a3f2d466f48e7f48bdbe5cc9b92ae4472](https://sepolia.uniscan.xyz/address/0x56dcd40a3f2d466f48e7f48bdbe5cc9b92ae4472) |
| StateView | [0xc199f1072a74d4e905aba1a84d9a45e2546b6222](https://sepolia.uniscan.xyz/address/0xc199f1072a74d4e905aba1a84d9a45e2546b6222) |
| UniversalRouter | [0xf70536b3bcc1bd1a972dc186a2cf84cc6da6be5d](https://sepolia.uniscan.xyz/address/0xf70536b3bcc1bd1a972dc186a2cf84cc6da6be5d) |
| TWAMMHook | [0x71fb1e68248d11178cde06d9faa68a61a519c0c0](https://sepolia.uniscan.xyz/address/0x71fb1e68248d11178cde06d9faa68a61a519c0c0) |
| TWAMMEngine | [0x2b124cb5640f7fbde6d3a96928485ef2964af369](https://sepolia.uniscan.xyz/address/0x2b124cb5640f7fbde6d3a96928485ef2964af369) |
| TWAMMExecutor | [0xb2f0d5f8fcf35d2f05ad5b6ad70eabf71f00bbb7](https://sepolia.uniscan.xyz/address/0xb2f0d5f8fcf35d2f05ad5b6ad70eabf71f00bbb7) |
| PingEmitter | [0x3841c6ebe6328bb8bc8908b82291b0fb148eeaec](https://sepolia.uniscan.xyz/address/0x3841c6ebe6328bb8bc8908b82291b0fb148eeaec) |

### Reactive Lasna (chainId 5318007)

| Contract | Address |
|---|---|
| Reactive System Contract | [0x0000000000000000000000000000000000fffFfF](https://lasna.reactscan.net/address/0x0000000000000000000000000000000000fffFfF) |
| TWAMMReactive (active) | [0xb2374E59B765e8ce92EC1822023B1865eCA70f4B](https://lasna.reactscan.net/address/0xb2374E59B765e8ce92EC1822023B1865eCA70f4B) |

## Latest Live Runtime Proof (Lasna)
- `OrderTracked`: [0x0d7ed76d7f590761b07a25ffaa84b83d91253376c00b7350c666fa3d194eb29c](https://lasna.reactscan.net/tx/0x0d7ed76d7f590761b07a25ffaa84b83d91253376c00b7350c666fa3d194eb29c)
- `ExecutionRequested`: [0x1354541f2b83ff2ae3eb07bdfa420f1269ba9ea3f790093f1226889e03d8c7ec](https://lasna.reactscan.net/tx/0x1354541f2b83ff2ae3eb07bdfa420f1269ba9ea3f790093f1226889e03d8c7ec)
- `Callback`: [0x1354541f2b83ff2ae3eb07bdfa420f1269ba9ea3f790093f1226889e03d8c7ec](https://lasna.reactscan.net/tx/0x1354541f2b83ff2ae3eb07bdfa420f1269ba9ea3f790093f1226889e03d8c7ec)

Full narrated tx ledger: [docs/txid.md](docs/txid.md)

## Testing
- Foundry suite includes unit, fuzz, and integration tests.
- Latest strict demo run reports 100% coverage across statements, branches, functions, and lines.
- Repro command:

```bash
cd contracts
forge coverage
forge coverage --ir-minimum
```

### Coverage Screenshot (`--ir-minimum`)
![forge coverage ir minimum](assets/forge-coverage-ir-minimum.png)

## Documentation Index
- [spec.md](spec.md)
- [docs/overview.md](docs/overview.md)
- [docs/architecture.md](docs/architecture.md)
- [docs/twamm-model.md](docs/twamm-model.md)
- [docs/security.md](docs/security.md)
- [docs/deployment.md](docs/deployment.md)
- [docs/txid.md](docs/txid.md)
- [docs/demo.md](docs/demo.md)
- [docs/api.md](docs/api.md)
- [docs/testing.md](docs/testing.md)
- [docs/frontend.md](docs/frontend.md)

## Assumptions / TBD
- Scheduling is event-driven; strict periodic cadence is intentionally not assumed.
- Heartbeat source priority is `TWAMMHeartbeat` from hook events, with `Ping` as backup trigger.
- Reactive runtime proof collection uses RNK RPC methods for event-backed evidence.

## Security Notes
- Callback authentication is enforced by callback proxy caller check plus ReactVM allowlist control.
- Slice execution is idempotent under callback hash replay protection and nonce gating.
- Remaining risk model and trust boundaries are documented in [docs/security.md](docs/security.md).

## License
MIT

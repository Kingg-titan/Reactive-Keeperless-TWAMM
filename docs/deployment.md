# Deployment

## Prerequisites
- Foundry
- Node.js 20+
- pnpm 9+
- `jq` (for tx URL extraction script)

## Bootstrap
```bash
./scripts/bootstrap.sh
```

This script pins Uniswap v4 dependencies to:
- `v4-periphery`: `3779387e5d296f39df543d23524b050f89a62917`
- recursive `v4-core` submodule commit from that pinned periphery revision

## Local (Anvil)
```bash
make deploy-local
make demo-local
```

## Unichain Sepolia + Reactive
```bash
make deploy-sepolia
make deploy-reactive
make demo-sepolia
```

Set env vars in `.env` (see `.env.example`).

## Live Deployment Addresses

### Unichain Sepolia (1301)

| Component | Address | Explorer |
|---|---|---|
| PoolManager | `0x00b036b58a818b1bc34d502d3fe730db729e62ac` | https://sepolia.uniscan.xyz/address/0x00b036b58a818b1bc34d502d3fe730db729e62ac |
| Callback Proxy | `0x9299472A6399Fd1027ebF067571Eb3e3D7837FC4` | https://sepolia.uniscan.xyz/address/0x9299472A6399Fd1027ebF067571Eb3e3D7837FC4 |
| PositionManager | `0xf969aee60879c54baaed9f3ed26147db216fd664` | https://sepolia.uniscan.xyz/address/0xf969aee60879c54baaed9f3ed26147db216fd664 |
| Quoter | `0x56dcd40a3f2d466f48e7f48bdbe5cc9b92ae4472` | https://sepolia.uniscan.xyz/address/0x56dcd40a3f2d466f48e7f48bdbe5cc9b92ae4472 |
| StateView | `0xc199f1072a74d4e905aba1a84d9a45e2546b6222` | https://sepolia.uniscan.xyz/address/0xc199f1072a74d4e905aba1a84d9a45e2546b6222 |
| UniversalRouter | `0xf70536b3bcc1bd1a972dc186a2cf84cc6da6be5d` | https://sepolia.uniscan.xyz/address/0xf70536b3bcc1bd1a972dc186a2cf84cc6da6be5d |
| TWAMMHook | `0x71fb1e68248d11178cde06d9faa68a61a519c0c0` | https://sepolia.uniscan.xyz/address/0x71fb1e68248d11178cde06d9faa68a61a519c0c0 |
| TWAMMEngine | `0x2b124cb5640f7fbde6d3a96928485ef2964af369` | https://sepolia.uniscan.xyz/address/0x2b124cb5640f7fbde6d3a96928485ef2964af369 |
| TWAMMExecutor | `0xb2f0d5f8fcf35d2f05ad5b6ad70eabf71f00bbb7` | https://sepolia.uniscan.xyz/address/0xb2f0d5f8fcf35d2f05ad5b6ad70eabf71f00bbb7 |
| PingEmitter | `0x3841c6ebe6328bb8bc8908b82291b0fb148eeaec` | https://sepolia.uniscan.xyz/address/0x3841c6ebe6328bb8bc8908b82291b0fb148eeaec |

### Reactive Lasna (5318007)

| Component | Address | Explorer |
|---|---|---|
| System Contract | `0x0000000000000000000000000000000000fffFfF` | https://lasna.reactscan.net/address/0x0000000000000000000000000000000000fffFfF |
| TWAMMReactive (active) | `0xb2374E59B765e8ce92EC1822023B1865eCA70f4B` | https://lasna.reactscan.net/address/0xb2374E59B765e8ce92EC1822023B1865eCA70f4B |

All tx hashes and execution narration are tracked in [txid.md](txid.md).

## Lasna Production Notes
Reactive subscriptions are environment-dependent. This repo uses a two-phase model:
- constructor soft-attempts subscriptions
- explicit retries are available post-deploy

### 1. Deploy reactive contract on Lasna
```bash
cd contracts
forge script script/DeployReactive.s.sol:DeployReactiveScript \
  --rpc-url "$REACTIVE_RPC_URL" \
  --broadcast \
  --gas-estimate-multiplier 300
```

### 2. Verify subscription state
```bash
cast call "$TWAMM_REACTIVE" "subscriptionsActive()(bool)" --rpc-url "$REACTIVE_RPC_URL"
cast call "$TWAMM_REACTIVE" "pendingSubscriptions()(uint256)" --rpc-url "$REACTIVE_RPC_URL"
cast call "$TWAMM_REACTIVE" "subscriptionsBitmap()(uint256)" --rpc-url "$REACTIVE_RPC_URL"
```

### 3. Retry pending subscriptions (only if needed)
```bash
cd contracts
forge script script/ActivateReactiveSubscriptions.s.sol:ActivateReactiveSubscriptionsScript \
  --rpc-url "$REACTIVE_RPC_URL" \
  --broadcast \
  --gas-estimate-multiplier 300
```

`STRICT_ACTIVATE_SUBSCRIPTIONS=true` can be enabled when you want fail-fast behavior.

### 4. Print tx URLs
```bash
./scripts/print_tx_urls.sh \
  contracts/broadcast/DeploySepolia.s.sol/1301/run-latest.json \
  contracts/broadcast/DeployReactive.s.sol/5318007/run-latest.json
```

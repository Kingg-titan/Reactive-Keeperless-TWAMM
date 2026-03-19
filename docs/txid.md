# Transaction IDs

This file tracks the latest successful strict demo run from `scripts/demo_script.sh`.

## Origin Deploy (Unichain Sepolia, Chain ID 1301)

| # | Contract | Function | Tx Hash | Explorer URL | Narration |
|---|---|---|---|---|---|
| 1 | TWAMMHook | `deploy` | `0xa3611cf3e8d941c7d6e1bd81e80e7a0c807e8736d014e8cc3ffb1d5de686eaff` | https://sepolia.uniscan.xyz/tx/0xa3611cf3e8d941c7d6e1bd81e80e7a0c807e8736d014e8cc3ffb1d5de686eaff | Deploy Uniswap v4 hook with before/after swap permissions. |
| 2 | TWAMMEngine | `deploy` | `0x330f7f2614095aee8496e53feb91b7321a5e02a3150aa01f43eb30e2c4dee309` | https://sepolia.uniscan.xyz/tx/0x330f7f2614095aee8496e53feb91b7321a5e02a3150aa01f43eb30e2c4dee309 | Deploy TWAMM order state engine. |
| 3 | TWAMMExecutor | `deploy` | `0xb91df6252091dcbeb8797f8aa317647a59ac812adc50cb51d07108b2d810ff0d` | https://sepolia.uniscan.xyz/tx/0xb91df6252091dcbeb8797f8aa317647a59ac812adc50cb51d07108b2d810ff0d | Deploy callback-authenticated slice executor. |
| 4 | TWAMMEngine | `setExecutor(address)` | `0x230990508c095569ec41b77a775742a6965817d6eb8a10c83da1287875e0970a` | https://sepolia.uniscan.xyz/tx/0x230990508c095569ec41b77a775742a6965817d6eb8a10c83da1287875e0970a | Wire engine to executor. |
| 5 | PingEmitter | `deploy` | `0x527ca72055a7583a632886c8b88d64bbc94f6689732ce2a2cc60d950b04dc9c1` | https://sepolia.uniscan.xyz/tx/0x527ca72055a7583a632886c8b88d64bbc94f6689732ce2a2cc60d950b04dc9c1 | Deploy permissionless backup heartbeat emitter. |

## Reactive Deploy (Lasna, Chain ID 5318007)

| # | Contract | Function | Tx Hash | Explorer URL | Narration |
|---|---|---|---|---|---|
| 1 | TWAMMReactive | `deploy` | `0xd67bfa05a29c316057c4f8b6cd5a3e498441a485b556a9495c7e5fcc539b7528` | https://lasna.reactscan.net/tx/0xd67bfa05a29c316057c4f8b6cd5a3e498441a485b556a9495c7e5fcc539b7528 | Deploy Reactive scheduler contract on Lasna. |
| 2 | TWAMMReactive | `retryPendingSubscriptions(uint256)` | `0xc6717eaba5d5c18324d6988c82eeba478fb7773eaacec33825e39ee0305bbbe0` | https://lasna.reactscan.net/tx/0xc6717eaba5d5c18324d6988c82eeba478fb7773eaacec33825e39ee0305bbbe0 | Retry non-active subscriptions. |

## User Demo Flow (Unichain Sepolia, Chain ID 1301)

| # | Contract | Function | Tx Hash | Explorer URL | Narration |
|---|---|---|---|---|---|
| 1 | MockERC20 | `deploy` | `0x78eb855d842431e974c027f259e19b13ea92ea16336311f04bc45d2f18642848` | https://sepolia.uniscan.xyz/tx/0x78eb855d842431e974c027f259e19b13ea92ea16336311f04bc45d2f18642848 | Deploy demo tokenIn. |
| 2 | MockERC20 | `deploy` | `0xf509fb4044f8fc0241056f96eb799ebec5a8f641404efcfea8136efbcc6d017d` | https://sepolia.uniscan.xyz/tx/0xf509fb4044f8fc0241056f96eb799ebec5a8f641404efcfea8136efbcc6d017d | Deploy demo tokenOut. |
| 3 | MockERC20 | `mint(address,uint256)` | `0xb436c70a5a1b18fb1047b49c49d60de5fc8cbce63a9713599d086b6e5583f45b` | https://sepolia.uniscan.xyz/tx/0xb436c70a5a1b18fb1047b49c49d60de5fc8cbce63a9713599d086b6e5583f45b | Mint tokenIn for user flow. |
| 4 | MockERC20 | `approve(address,uint256)` | `0x3ead1a0113bf19f8d055f971c7ae46f72311c130813a39325c8db0eb10100fc3` | https://sepolia.uniscan.xyz/tx/0x3ead1a0113bf19f8d055f971c7ae46f72311c130813a39325c8db0eb10100fc3 | Approve TWAMMEngine spend. |
| 5 | TWAMMEngine | `createOrder(...)` | `0x8c4e80309a7da35e4382e8b763fe29c8ed807a94514591e390b38aead2a87712` | https://sepolia.uniscan.xyz/tx/0x8c4e80309a7da35e4382e8b763fe29c8ed807a94514591e390b38aead2a87712 | Create user TWAMM order. |
| 6 | PingEmitter | `ping(bytes32)` | `0x65f9fd111de42f76e2ff54e1c345f36f0057538522b2982f972760c3f1b649f3` | https://sepolia.uniscan.xyz/tx/0x65f9fd111de42f76e2ff54e1c345f36f0057538522b2982f972760c3f1b649f3 | Emit backup heartbeat event. |

## Reactive Runtime Proof (Lasna, Chain ID 5318007)

| # | Source | Event/Action | Tx Hash | Explorer URL | Narration |
|---|---|---|---|---|---|
| 1 | Reactive | `OrderTracked(orderId)` | `0x0d7ed76d7f590761b07a25ffaa84b83d91253376c00b7350c666fa3d194eb29c` | https://lasna.reactscan.net/tx/0x0d7ed76d7f590761b07a25ffaa84b83d91253376c00b7350c666fa3d194eb29c | Reactive VM ingested `OrderCreated` for the demo order. |
| 2 | Reactive | `ExecutionRequested(orderId,...)` | `0x1354541f2b83ff2ae3eb07bdfa420f1269ba9ea3f790093f1226889e03d8c7ec` | https://lasna.reactscan.net/tx/0x1354541f2b83ff2ae3eb07bdfa420f1269ba9ea3f790093f1226889e03d8c7ec | Reactive scheduler detected a due slice and emitted execution intent. |
| 3 | Reactive | `Callback(chain,executor,gas,payload)` | `0x1354541f2b83ff2ae3eb07bdfa420f1269ba9ea3f790093f1226889e03d8c7ec` | https://lasna.reactscan.net/tx/0x1354541f2b83ff2ae3eb07bdfa420f1269ba9ea3f790093f1226889e03d8c7ec | Reactive emitted callback payload toward destination executor. |

## Runtime Snapshot

- `TWAMMReactive.subscriptionsActive() = true`
- `TWAMMReactive.pendingSubscriptions() = 0`
- `TWAMMReactive.subscriptionsBitmap() = 63`
- Demo `orderId`: `0x9fbd0cd51950807dfa69e1ac5e8013356bb3fc199783b17c00914fa254682d2f`
- Demo `poolId`: `0xd5774c394ff86168915ec0dd58f3713e39833f9ade94b237fb86e7f7150322a0`

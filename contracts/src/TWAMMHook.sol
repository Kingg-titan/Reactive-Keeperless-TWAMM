// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {BaseHook} from "@uniswap/v4-periphery/src/utils/BaseHook.sol";
import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {PoolId, PoolIdLibrary} from "@uniswap/v4-core/src/types/PoolId.sol";
import {BalanceDelta} from "@uniswap/v4-core/src/types/BalanceDelta.sol";
import {BeforeSwapDelta, BeforeSwapDeltaLibrary} from "@uniswap/v4-core/src/types/BeforeSwapDelta.sol";
import {SwapParams} from "@uniswap/v4-core/src/types/PoolOperation.sol";

contract TWAMMHook is BaseHook {
    using PoolIdLibrary for PoolKey;

    event TWAMMHeartbeat(
        bytes32 indexed poolId,
        address indexed trigger,
        uint256 timestamp,
        uint256 blockNumber
    );

    event SwapTelemetry(
        bytes32 indexed poolId,
        bool indexed zeroForOne,
        int256 amountSpecified,
        int128 amount0,
        int128 amount1,
        uint256 timestamp
    );

    mapping(bytes32 => uint256) public heartbeatCount;
    mapping(bytes32 => uint256) public lastHeartbeatAt;

    constructor(IPoolManager _poolManager) BaseHook(_poolManager) {}

    function getHookPermissions() public pure override returns (Hooks.Permissions memory) {
        return Hooks.Permissions({
            beforeInitialize: false,
            afterInitialize: false,
            beforeAddLiquidity: false,
            afterAddLiquidity: false,
            beforeRemoveLiquidity: false,
            afterRemoveLiquidity: false,
            beforeSwap: true,
            afterSwap: true,
            beforeDonate: false,
            afterDonate: false,
            beforeSwapReturnDelta: false,
            afterSwapReturnDelta: false,
            afterAddLiquidityReturnDelta: false,
            afterRemoveLiquidityReturnDelta: false
        });
    }

    function _beforeSwap(address, PoolKey calldata key, SwapParams calldata, bytes calldata)
        internal
        override
        returns (bytes4, BeforeSwapDelta, uint24)
    {
        _emitHeartbeat(key, tx.origin);
        return (BaseHook.beforeSwap.selector, BeforeSwapDeltaLibrary.ZERO_DELTA, 0);
    }

    function _afterSwap(address, PoolKey calldata key, SwapParams calldata params, BalanceDelta delta, bytes calldata)
        internal
        override
        returns (bytes4, int128)
    {
        bytes32 poolId = PoolId.unwrap(key.toId());

        emit SwapTelemetry(
            poolId,
            params.zeroForOne,
            params.amountSpecified,
            delta.amount0(),
            delta.amount1(),
            block.timestamp
        );

        _emitHeartbeat(key, tx.origin);

        return (BaseHook.afterSwap.selector, 0);
    }

    function _emitHeartbeat(PoolKey calldata key, address trigger) internal {
        bytes32 poolId = PoolId.unwrap(key.toId());

        heartbeatCount[poolId] += 1;
        lastHeartbeatAt[poolId] = block.timestamp;

        emit TWAMMHeartbeat(poolId, trigger, block.timestamp, block.number);
    }
}

// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";

import {TWAMMHook} from "../src/TWAMMHook.sol";

import {IHooks} from "@uniswap/v4-core/src/interfaces/IHooks.sol";
import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {PoolId, PoolIdLibrary} from "@uniswap/v4-core/src/types/PoolId.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {SwapParams} from "@uniswap/v4-core/src/types/PoolOperation.sol";
import {BalanceDelta, toBalanceDelta} from "@uniswap/v4-core/src/types/BalanceDelta.sol";

contract TWAMMHookTest is Test {
    using PoolIdLibrary for PoolKey;

    address internal poolManager = address(0xBEEF);
    TWAMMHook internal hook;
    PoolKey internal poolKey;

    function setUp() public {
        address flags = address(
            uint160(Hooks.BEFORE_SWAP_FLAG | Hooks.AFTER_SWAP_FLAG) ^ (uint160(0x5555) << 144)
        );

        deployCodeTo("TWAMMHook.sol:TWAMMHook", abi.encode(poolManager), flags);
        hook = TWAMMHook(flags);

        poolKey = PoolKey({
            currency0: Currency.wrap(address(0x1111)),
            currency1: Currency.wrap(address(0x2222)),
            fee: 3000,
            tickSpacing: 60,
            hooks: IHooks(address(hook))
        });
    }

    function testOnlyPoolManagerCanCallEntryPoints() public {
        SwapParams memory params = SwapParams({
            zeroForOne: true,
            amountSpecified: int256(1e18),
            sqrtPriceLimitX96: 0
        });

        vm.expectRevert();
        hook.beforeSwap(address(this), poolKey, params, bytes(""));
    }

    function testHeartbeatUpdatesOnBeforeSwapAndAfterSwap() public {
        SwapParams memory params = SwapParams({
            zeroForOne: true,
            amountSpecified: int256(1e18),
            sqrtPriceLimitX96: 0
        });

        bytes32 poolId = PoolId.unwrap(poolKey.toId());

        vm.prank(poolManager);
        hook.beforeSwap(address(this), poolKey, params, bytes(""));

        assertEq(hook.heartbeatCount(poolId), 1);

        BalanceDelta delta = toBalanceDelta(int128(-1e6), int128(2e6));

        vm.prank(poolManager);
        hook.afterSwap(address(this), poolKey, params, delta, bytes(""));

        assertEq(hook.heartbeatCount(poolId), 2);
        assertEq(hook.lastHeartbeatAt(poolId), block.timestamp);
    }
}

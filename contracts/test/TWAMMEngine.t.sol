// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";

import {TWAMMEngine} from "../src/TWAMMEngine.sol";
import {MockERC20} from "./mocks/MockERC20.sol";

contract TWAMMEngineTest is Test {
    TWAMMEngine internal engine;
    MockERC20 internal tokenIn;
    MockERC20 internal tokenOut;

    address internal owner = address(0xA11CE);
    address internal executor = address(0xBEEF);
    address internal user = address(0xCAFE);

    function setUp() public {
        engine = new TWAMMEngine(owner, executor);
        tokenIn = new MockERC20("Token In", "TIN", 18);
        tokenOut = new MockERC20("Token Out", "TOUT", 18);

        tokenIn.mint(user, 1_000_000e18);
    }

    function _createOrder() internal returns (bytes32 orderId) {
        vm.startPrank(user);
        tokenIn.approve(address(engine), type(uint256).max);
        orderId = engine.createOrder(
            bytes32(uint256(1234)),
            address(tokenIn),
            address(tokenOut),
            1_000e18,
            block.timestamp,
            block.timestamp + 1 hours,
            5 minutes
        );
        vm.stopPrank();
    }

    function testCreateOrderStoresState() public {
        bytes32 orderId = _createOrder();

        (TWAMMEngine.TWAMMOrder memory order, TWAMMEngine.ExecutionState memory execution) = engine.getOrder(orderId);
        assertEq(order.user, user);
        assertEq(order.totalAmount, 1_000e18);
        assertEq(uint256(order.status), uint256(TWAMMEngine.OrderStatus.Active));
        assertEq(execution.sliceNonce, 0);
        assertEq(tokenIn.balanceOf(address(engine)), 1_000e18);
    }

    function testExecuteSliceAdvancesNonceAndAmount() public {
        bytes32 orderId = _createOrder();

        vm.warp(block.timestamp + 10 minutes);

        vm.prank(executor);
        (uint256 amountIn, uint64 nextNonce, bool completed) = engine.executeOrderSlice(
            orderId,
            1,
            block.timestamp,
            type(uint256).max
        );

        assertGt(amountIn, 0);
        assertEq(nextNonce, 2);
        assertFalse(completed);

        (, TWAMMEngine.ExecutionState memory execution) = engine.getOrder(orderId);
        assertEq(execution.sliceNonce, 1);
    }

    function testReplayWithSameNonceReverts() public {
        bytes32 orderId = _createOrder();
        vm.warp(block.timestamp + 10 minutes);

        vm.prank(executor);
        engine.executeOrderSlice(orderId, 1, block.timestamp, type(uint256).max);

        vm.warp(block.timestamp + 6 minutes);
        vm.prank(executor);
        vm.expectRevert(TWAMMEngine.InvalidSliceNonce.selector);
        engine.executeOrderSlice(orderId, 1, block.timestamp, type(uint256).max);
    }

    function testCancelOrderReturnsRemaining() public {
        bytes32 orderId = _createOrder();
        uint256 userBalanceBefore = tokenIn.balanceOf(user);

        vm.prank(user);
        engine.cancelOrder(orderId);

        uint256 userBalanceAfter = tokenIn.balanceOf(user);
        assertEq(userBalanceAfter, userBalanceBefore + 1_000e18);

        (TWAMMEngine.TWAMMOrder memory order,) = engine.getOrder(orderId);
        assertEq(uint256(order.status), uint256(TWAMMEngine.OrderStatus.Cancelled));
    }
}

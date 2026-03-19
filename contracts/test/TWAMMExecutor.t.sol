// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";

import {TWAMMEngine} from "../src/TWAMMEngine.sol";
import {TWAMMExecutor} from "../src/TWAMMExecutor.sol";
import {MockERC20} from "./mocks/MockERC20.sol";

contract TWAMMExecutorTest is Test {
    TWAMMEngine internal engine;
    TWAMMExecutor internal executor;

    MockERC20 internal tokenIn;
    MockERC20 internal tokenOut;

    address internal owner = address(0xA11CE);
    address internal callbackProxy = address(0xC0FFEE);
    address internal reactVmId = address(0xD00D);
    address internal user = address(0xBABE);

    bytes32 internal orderId;

    function setUp() public {
        engine = new TWAMMEngine(owner, owner);
        executor = new TWAMMExecutor(owner, callbackProxy, reactVmId, engine);

        vm.prank(owner);
        engine.setExecutor(address(executor));

        tokenIn = new MockERC20("Token In", "TIN", 18);
        tokenOut = new MockERC20("Token Out", "TOUT", 18);

        tokenIn.mint(user, 1_000_000e18);

        vm.startPrank(user);
        tokenIn.approve(address(engine), type(uint256).max);
        orderId = engine.createOrder(
            bytes32(uint256(55)),
            address(tokenIn),
            address(tokenOut),
            1_000e18,
            block.timestamp,
            block.timestamp + 1 hours,
            5 minutes
        );
        vm.stopPrank();

        vm.warp(block.timestamp + 10 minutes);
    }

    function testExecuteSliceViaCallbackProxy() public {
        vm.prank(callbackProxy);
        (uint256 amountIn, uint64 nextNonce, bool completed) =
            executor.executeSlice(reactVmId, orderId, 1, type(uint256).max);

        assertGt(amountIn, 0);
        assertEq(nextNonce, 2);
        assertFalse(completed);
    }

    function testRejectsWrongSender() public {
        vm.expectRevert(TWAMMExecutor.Unauthorized.selector);
        executor.executeSlice(reactVmId, orderId, 1, type(uint256).max);
    }

    function testRejectsWrongReactVmId() public {
        vm.prank(callbackProxy);
        vm.expectRevert(TWAMMExecutor.InvalidReactVmId.selector);
        executor.executeSlice(address(0x1234), orderId, 1, type(uint256).max);
    }

    function testRejectsDuplicateCallbackReplay() public {
        vm.prank(callbackProxy);
        executor.executeSlice(reactVmId, orderId, 1, type(uint256).max);

        vm.warp(block.timestamp + 6 minutes);
        vm.prank(callbackProxy);
        vm.expectRevert(TWAMMExecutor.DuplicateCallback.selector);
        executor.executeSlice(reactVmId, orderId, 1, type(uint256).max);
    }
}

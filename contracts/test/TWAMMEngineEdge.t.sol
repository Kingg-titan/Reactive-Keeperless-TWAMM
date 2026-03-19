// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";

import {TWAMMEngine} from "../src/TWAMMEngine.sol";
import {MockERC20} from "./mocks/MockERC20.sol";
import {ToggleERC20} from "./mocks/ToggleERC20.sol";

contract TWAMMEngineEdgeTest is Test {
    TWAMMEngine internal engine;
    MockERC20 internal tokenOut;
    ToggleERC20 internal tokenIn;

    address internal owner = address(0xA11CE);
    address internal executor = address(0xBEEF);
    address internal user = address(0xCAFE);

    function setUp() public {
        engine = new TWAMMEngine(owner, executor);
        tokenIn = new ToggleERC20("Token In", "TIN", 18);
        tokenOut = new MockERC20("Token Out", "TOUT", 18);

        tokenIn.mint(user, 10_000_000e18);

        vm.startPrank(user);
        tokenIn.approve(address(engine), type(uint256).max);
        vm.stopPrank();
    }

    function _createOrder(uint256 start, uint256 end, uint256 interval, uint256 amount) internal returns (bytes32 id) {
        vm.prank(user);
        id = engine.createOrder(
            bytes32(uint256(77)),
            address(tokenIn),
            address(tokenOut),
            amount,
            start,
            end,
            interval
        );
    }

    function testConstructorRejectsZeroAddresses() public {
        vm.expectRevert(TWAMMEngine.ZeroAddress.selector);
        new TWAMMEngine(address(0), executor);

        vm.expectRevert(TWAMMEngine.ZeroAddress.selector);
        new TWAMMEngine(owner, address(0));
    }

    function testSetOwnerAuthAndValidation() public {
        vm.expectRevert(TWAMMEngine.Unauthorized.selector);
        engine.setOwner(address(1));

        vm.prank(owner);
        vm.expectRevert(TWAMMEngine.ZeroAddress.selector);
        engine.setOwner(address(0));

        vm.prank(owner);
        engine.setOwner(address(0x1234));
        assertEq(engine.owner(), address(0x1234));
    }

    function testSetExecutorAuthAndValidation() public {
        vm.expectRevert(TWAMMEngine.Unauthorized.selector);
        engine.setExecutor(address(1));

        vm.prank(owner);
        vm.expectRevert(TWAMMEngine.ZeroAddress.selector);
        engine.setExecutor(address(0));

        vm.prank(owner);
        engine.setExecutor(address(0xABCD));
        assertEq(engine.executor(), address(0xABCD));
    }

    function testCreateOrderValidationFailures() public {
        vm.prank(user);
        vm.expectRevert(TWAMMEngine.ZeroAddress.selector);
        engine.createOrder(bytes32(uint256(1)), address(0), address(tokenOut), 1e18, block.timestamp, block.timestamp + 100, 10);

        vm.prank(user);
        vm.expectRevert(TWAMMEngine.InvalidTiming.selector);
        engine.createOrder(
            bytes32(uint256(1)),
            address(tokenIn),
            address(tokenIn),
            1e18,
            block.timestamp,
            block.timestamp + 100,
            10
        );

        vm.prank(user);
        vm.expectRevert(TWAMMEngine.InvalidAmount.selector);
        engine.createOrder(
            bytes32(uint256(1)),
            address(tokenIn),
            address(tokenOut),
            0,
            block.timestamp,
            block.timestamp + 100,
            10
        );

        vm.prank(user);
        vm.expectRevert(TWAMMEngine.InvalidTiming.selector);
        engine.createOrder(
            bytes32(uint256(1)),
            address(tokenIn),
            address(tokenOut),
            1e18,
            block.timestamp + 100,
            block.timestamp + 50,
            10
        );

        vm.prank(user);
        vm.expectRevert(TWAMMEngine.InvalidInterval.selector);
        engine.createOrder(
            bytes32(uint256(1)),
            address(tokenIn),
            address(tokenOut),
            1e18,
            block.timestamp,
            block.timestamp + 100,
            0
        );

        vm.prank(user);
        vm.expectRevert(TWAMMEngine.InvalidInterval.selector);
        engine.createOrder(
            bytes32(uint256(1)),
            address(tokenIn),
            address(tokenOut),
            1e18,
            block.timestamp,
            block.timestamp + 100,
            101
        );
    }

    function testCreateOrderAdjustsPastStartAndSupportsFutureStart() public {
        vm.warp(1_000);

        bytes32 idPast = _createOrder(block.timestamp - 100, block.timestamp + 200, 10, 10e18);
        (TWAMMEngine.TWAMMOrder memory past,) = engine.getOrder(idPast);
        assertEq(past.startTime, block.timestamp);

        bytes32 idFuture = _createOrder(block.timestamp + 100, block.timestamp + 400, 10, 20e18);
        (TWAMMEngine.TWAMMOrder memory future,) = engine.getOrder(idFuture);
        assertEq(future.startTime, block.timestamp + 100);
    }

    function testCreateOrderRevertsOnTransferFromFailure() public {
        tokenIn.setFailures(false, true);

        vm.prank(user);
        vm.expectRevert(TWAMMEngine.TransferFailed.selector);
        engine.createOrder(
            bytes32(uint256(1)),
            address(tokenIn),
            address(tokenOut),
            1e18,
            block.timestamp,
            block.timestamp + 100,
            10
        );
    }

    function testCancelOrderValidationAndTransferFailure() public {
        bytes32 id = _createOrder(block.timestamp, block.timestamp + 200, 10, 100e18);

        vm.expectRevert(TWAMMEngine.InvalidOrderStatus.selector);
        engine.cancelOrder(bytes32("missing"));

        vm.expectRevert(TWAMMEngine.Unauthorized.selector);
        engine.cancelOrder(id);

        tokenIn.setFailures(true, false);
        vm.prank(user);
        vm.expectRevert(TWAMMEngine.TransferFailed.selector);
        engine.cancelOrder(id);
    }

    function testExecuteOrderSliceValidationBranches() public {
        bytes32 id = _createOrder(block.timestamp + 100, block.timestamp + 400, 50, 100e18);

        vm.expectRevert(TWAMMEngine.Unauthorized.selector);
        engine.executeOrderSlice(id, 1, block.timestamp + 50, type(uint256).max);

        vm.prank(executor);
        vm.expectRevert(TWAMMEngine.SliceNotDue.selector);
        engine.executeOrderSlice(id, 1, block.timestamp + 50, type(uint256).max);

        vm.warp(block.timestamp + 100);

        vm.prank(executor);
        vm.expectRevert(TWAMMEngine.SliceNotDue.selector);
        engine.executeOrderSlice(id, 1, block.timestamp, type(uint256).max);

        vm.warp(block.timestamp + 51);

        vm.prank(executor);
        vm.expectRevert(TWAMMEngine.InvalidSliceNonce.selector);
        engine.executeOrderSlice(id, 2, block.timestamp, type(uint256).max);

        vm.prank(executor);
        engine.executeOrderSlice(id, 1, block.timestamp, type(uint256).max);

        vm.prank(executor);
        vm.expectRevert(TWAMMEngine.SliceIntervalNotMet.selector);
        engine.executeOrderSlice(id, 2, block.timestamp, type(uint256).max);
    }

    function testExecuteOrderSliceHandlesInvalidStatusAndCompletion() public {
        vm.prank(executor);
        vm.expectRevert(TWAMMEngine.InvalidOrderStatus.selector);
        engine.executeOrderSlice(bytes32("none"), 1, block.timestamp, type(uint256).max);

        bytes32 id = _createOrder(block.timestamp, block.timestamp + 100, 1, 10e18);

        vm.warp(block.timestamp + 100);
        vm.prank(executor);
        (, , bool completed) = engine.executeOrderSlice(id, 1, block.timestamp, type(uint256).max);
        assertTrue(completed);

        (TWAMMEngine.TWAMMOrder memory order,) = engine.getOrder(id);
        assertEq(uint256(order.status), uint256(TWAMMEngine.OrderStatus.Completed));

        vm.prank(executor);
        vm.expectRevert(TWAMMEngine.InvalidOrderStatus.selector);
        engine.executeOrderSlice(id, 2, block.timestamp + 1, type(uint256).max);
    }

    function testViewHelpersForInactiveAndEmptyOrders() public {
        assertEq(engine.progressBps(bytes32("unknown")), 0);
        assertEq(engine.computeDueAmount(bytes32("unknown"), block.timestamp), 0);

        bytes32 id = _createOrder(block.timestamp, block.timestamp + 100, 1, 10e18);
        vm.prank(user);
        engine.cancelOrder(id);

        assertEq(engine.computeDueAmount(id, block.timestamp + 100), 0);
    }
}

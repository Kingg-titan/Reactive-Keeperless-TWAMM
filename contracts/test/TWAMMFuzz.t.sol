// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";

import {ReentrancyLock} from "../src/base/ReentrancyLock.sol";
import {TimeUtils} from "../src/libraries/TimeUtils.sol";
import {TWAMMMath} from "../src/libraries/TWAMMMath.sol";

import {PingEmitter} from "../src/PingEmitter.sol";
import {TWAMMEngine} from "../src/TWAMMEngine.sol";
import {MockERC20} from "./mocks/MockERC20.sol";

contract ReentrancyHarness is ReentrancyLock {
    function enter(uint256 depth) external nonReentrant {
        if (depth > 0) {
            this.enter(depth - 1);
        }
    }
}

contract MathHarness {
    function cumulative(uint256 totalAmount, uint256 startTime, uint256 endTime, uint256 timestamp)
        external
        pure
        returns (uint256)
    {
        return TWAMMMath.cumulativeTarget(totalAmount, startTime, endTime, timestamp);
    }
}

contract TWAMMFuzzTest is Test {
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
        tokenIn.mint(user, type(uint128).max);

        vm.startPrank(user);
        tokenIn.approve(address(engine), type(uint256).max);
        vm.stopPrank();
    }

    function _createOrder(uint256 totalAmount, uint256 duration, uint256 interval) internal returns (bytes32 id) {
        vm.prank(user);
        id = engine.createOrder(
            bytes32(uint256(1)),
            address(tokenIn),
            address(tokenOut),
            totalAmount,
            block.timestamp,
            block.timestamp + duration,
            interval
        );
    }

    function testPingEmitterCoverage() public {
        PingEmitter emitter = new PingEmitter();
        emitter.ping(bytes32(uint256(1)));
    }

    function testReentrancyLockCoverage() public {
        ReentrancyHarness h = new ReentrancyHarness();
        h.enter(0);

        vm.expectRevert(ReentrancyLock.ReentrancyDetected.selector);
        h.enter(1);
    }

    function testFuzzClampTimestamp(uint256 ts, uint256 bound) public pure {
        uint256 clamped = TimeUtils.clampTimestamp(ts, bound);
        assertLe(clamped, bound);
        if (ts <= bound) {
            assertEq(clamped, ts);
        } else {
            assertEq(clamped, bound);
        }
    }

    function testFuzzIntervalElapsed(uint64 last, uint32 interval, uint64 current) public pure {
        bool elapsed = TimeUtils.isIntervalElapsed(last, interval, current);

        if (interval == 0 || last == 0) {
            assertTrue(elapsed);
        } else {
            assertEq(elapsed, uint256(current) >= uint256(last) + uint256(interval));
        }
    }

    function testFuzzCumulativeTargetMonotonic(uint128 totalAmount, uint32 duration, uint32 t1, uint32 t2) public {
        vm.assume(totalAmount > 0);
        vm.assume(duration > 1);

        uint256 start = 1_000;
        uint256 end = start + duration;

        uint256 ts1 = start + (uint256(t1) % duration);
        uint256 ts2 = start + (uint256(t2) % duration);
        if (ts1 > ts2) {
            (ts1, ts2) = (ts2, ts1);
        }

        uint256 v1 = TWAMMMath.cumulativeTarget(totalAmount, start, end, ts1);
        uint256 v2 = TWAMMMath.cumulativeTarget(totalAmount, start, end, ts2);

        assertLe(v1, v2);
        assertLe(v2, totalAmount);
    }

    function testTWAMMMathEdgeCoverage() public {
        MathHarness harness = new MathHarness();

        vm.expectRevert(TWAMMMath.InvalidTimeRange.selector);
        harness.cumulative(100, 10, 10, 10);

        assertEq(TWAMMMath.cumulativeTarget(100, 10, 20, 5), 0);
        assertEq(TWAMMMath.cumulativeTarget(100, 10, 20, 20), 100);

        assertEq(TWAMMMath.dueAmount(100, 100, 10, 20, 15), 0);
        assertEq(TWAMMMath.dueAmount(100, 20, 10, 20, 10), 0);

        assertEq(TWAMMMath.boundedSlice(100, 90, 80), 80);
        assertEq(TWAMMMath.remainingAmount(100, 120), 0);
        assertEq(TWAMMMath.executionProgressBps(0, 10), 0);
        assertEq(TWAMMMath.nextDueTimestamp(10, 100, 30, 0), 10);
        assertEq(TWAMMMath.nextDueTimestamp(10, 100, 30, 90), 100);
    }

    function testFuzzCreateOrderAndProgress(uint96 totalAmount, uint32 duration, uint32 interval) public {
        uint256 amount = bound(uint256(totalAmount), 1e6, 1e24);
        uint256 dur = bound(uint256(duration), 60, 7 days);
        uint256 intv = bound(uint256(interval), 1, dur);

        bytes32 id = _createOrder(amount, dur, intv);

        uint256 progress = engine.progressBps(id);
        assertEq(progress, 0);

        (TWAMMEngine.TWAMMOrder memory order,) = engine.getOrder(id);
        assertEq(order.totalAmount, amount);
        assertEq(order.sliceInterval, intv);
    }

    function testFuzzExecuteSliceBounds(uint96 totalAmount, uint32 duration, uint32 interval, uint32 warpDelta) public {
        uint256 amount = bound(uint256(totalAmount), 1e6, 1e24);
        uint256 dur = bound(uint256(duration), 120, 2 days);
        uint256 intv = bound(uint256(interval), 1, dur);

        bytes32 id = _createOrder(amount, dur, intv);

        uint256 warpTo = block.timestamp + bound(uint256(warpDelta), 1, dur);
        vm.warp(warpTo);

        uint256 due = engine.computeDueAmount(id, warpTo);
        if (due == 0) {
            vm.prank(executor);
            vm.expectRevert(TWAMMEngine.SliceNotDue.selector);
            engine.executeOrderSlice(id, 1, warpTo, type(uint256).max);
            return;
        }

        vm.prank(executor);
        (uint256 amountIn,,) = engine.executeOrderSlice(id, 1, warpTo, type(uint256).max);

        assertGt(amountIn, 0);
        assertLe(amountIn, amount);

        (TWAMMEngine.TWAMMOrder memory order, TWAMMEngine.ExecutionState memory state) = engine.getOrder(id);
        assertEq(state.sliceNonce, 1);
        assertEq(order.lastExecutionTime, warpTo);
        assertLe(order.executedAmount, order.totalAmount);
    }
}

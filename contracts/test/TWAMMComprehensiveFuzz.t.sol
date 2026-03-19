// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";
import {Vm} from "forge-std/Vm.sol";

import {IReactive} from "../src/reactive/interfaces/IReactive.sol";
import {TWAMMEngine} from "../src/TWAMMEngine.sol";
import {TWAMMExecutor} from "../src/TWAMMExecutor.sol";
import {TWAMMReactive} from "../src/TWAMMReactive.sol";
import {TWAMMMath} from "../src/libraries/TWAMMMath.sol";
import {MockERC20} from "./mocks/MockERC20.sol";

contract TWAMMComprehensiveFuzzTest is Test {
    address internal constant SERVICE_SENTINEL = 0x0000000000000000000000000000000000fffFfF;
    uint256 internal constant ORDER_CREATED_TOPIC =
        uint256(keccak256("OrderCreated(bytes32,address,bytes32,address,address,uint256,uint256,uint256,uint256)"));

    address internal constant CALLBACK_PROXY = address(0xC0FFEE);
    address internal constant REACT_VM_ID = address(0xD00D);

    address internal hook = address(0x1111);
    address internal ping = address(0x2222);
    address internal engineAddr = address(0x3333);
    address internal executorAddr = address(0x4444);
    bytes32 internal poolA = keccak256("pool-a");

    TWAMMEngine internal engine;
    TWAMMExecutor internal executor;
    MockERC20 internal tokenIn;
    MockERC20 internal tokenOut;

    address internal user = address(0xABCD);

    function setUp() public {
        engine = new TWAMMEngine(address(this), address(this));
        executor = new TWAMMExecutor(address(this), CALLBACK_PROXY, REACT_VM_ID, engine);
        engine.setExecutor(address(executor));

        tokenIn = new MockERC20("Token In", "TIN", 18);
        tokenOut = new MockERC20("Token Out", "TOUT", 18);

        tokenIn.mint(user, type(uint128).max);
        vm.startPrank(user);
        tokenIn.approve(address(engine), type(uint256).max);
        vm.stopPrank();
    }

    function _createOrder(uint256 amount, uint256 duration, uint256 interval) internal returns (bytes32 id) {
        vm.prank(user);
        id = engine.createOrder(
            bytes32(uint256(77)),
            address(tokenIn),
            address(tokenOut),
            amount,
            block.timestamp,
            block.timestamp + duration,
            interval
        );
    }

    function _record(
        address emitter,
        uint256 topic0,
        uint256 topic1,
        uint256 topic2,
        uint256 topic3,
        bytes memory data
    ) internal view returns (IReactive.LogRecord memory rec) {
        uint256 blockNumber = block.number;
        uint256 priorBlockHash = blockNumber == 0 ? 0 : uint256(blockhash(blockNumber - 1));
        rec = IReactive.LogRecord({
            chain_id: block.chainid,
            _contract: emitter,
            topic_0: topic0,
            topic_1: topic1,
            topic_2: topic2,
            topic_3: topic3,
            data: data,
            block_number: blockNumber,
            op_code: 0,
            block_hash: priorBlockHash,
            tx_hash: 0,
            log_index: 0
        });
    }

    function _orderCreatedLog(bytes32 orderId, uint256 startTime, uint256 endTime, uint256 interval)
        internal
        view
        returns (IReactive.LogRecord memory)
    {
        bytes memory data = abi.encode(address(0xAAA1), address(0xAAA2), 1_000e18, startTime, endTime, interval);
        return _record(
            engineAddr,
            ORDER_CREATED_TOPIC,
            uint256(orderId),
            uint256(uint160(address(this))),
            uint256(poolA),
            data
        );
    }

    function testFuzzEngineSequentialSlicesMonotonic(
        uint96 totalAmount,
        uint32 duration,
        uint8 intervalDivisor,
        uint8 maxSteps
    ) public {
        uint256 amount = bound(uint256(totalAmount), 1e6, 1e24);
        uint256 dur = bound(uint256(duration), 300, 7 days);
        uint256 divisor = bound(uint256(intervalDivisor), 1, 20);
        uint256 interval = dur / divisor;
        if (interval == 0) interval = 1;

        bytes32 id = _createOrder(amount, dur, interval);

        vm.warp(block.timestamp + interval);

        uint64 nonce = 1;
        uint256 steps = bound(uint256(maxSteps), 1, 32);
        uint256 prevExecuted = 0;

        for (uint256 i = 0; i < steps; i++) {
            uint256 due = engine.computeDueAmount(id, block.timestamp);
            if (due == 0) {
                uint256 nextTs = block.timestamp + interval;
                (TWAMMEngine.TWAMMOrder memory orderSnapshot,) = engine.getOrder(id);
                if (nextTs > orderSnapshot.endTime) nextTs = orderSnapshot.endTime;
                vm.warp(nextTs);
                continue;
            }

            vm.prank(address(executor));
            (uint256 amountIn,, bool completed) = engine.executeOrderSlice(id, nonce, block.timestamp, type(uint256).max);
            assertGt(amountIn, 0);

            (TWAMMEngine.TWAMMOrder memory order, TWAMMEngine.ExecutionState memory state) = engine.getOrder(id);
            assertGe(order.executedAmount, prevExecuted);
            assertLe(order.executedAmount, order.totalAmount);
            assertEq(state.sliceNonce, nonce);
            assertEq(state.totalSlicesExecuted, nonce);

            prevExecuted = order.executedAmount;
            if (completed) {
                assertEq(uint256(order.status), uint256(TWAMMEngine.OrderStatus.Completed));
                break;
            }

            nonce += 1;
            vm.warp(block.timestamp + interval);
        }
    }

    function testFuzzExecutorRejectsWrongReactVm(address wrongVm, uint96 totalAmount, uint32 duration) public {
        vm.assume(wrongVm != REACT_VM_ID);

        uint256 amount = bound(uint256(totalAmount), 1e6, 1e22);
        uint256 dur = bound(uint256(duration), 600, 3 days);
        bytes32 id = _createOrder(amount, dur, 60);

        vm.warp(block.timestamp + 600);
        vm.prank(CALLBACK_PROXY);
        vm.expectRevert(TWAMMExecutor.InvalidReactVmId.selector);
        executor.executeSlice(wrongVm, id, 1, type(uint256).max);
    }

    function testFuzzExecutorReplayProtection(uint96 totalAmount, uint32 duration, uint96 maxAmountInRaw) public {
        uint256 amount = bound(uint256(totalAmount), 1e6, 1e22);
        uint256 dur = bound(uint256(duration), 600, 3 days);
        uint256 maxAmountIn = bound(uint256(maxAmountInRaw), 1, amount);

        bytes32 id = _createOrder(amount, dur, 60);

        vm.warp(block.timestamp + 600);

        vm.prank(CALLBACK_PROXY);
        executor.executeSlice(REACT_VM_ID, id, 1, maxAmountIn);

        vm.prank(CALLBACK_PROXY);
        vm.expectRevert(TWAMMExecutor.DuplicateCallback.selector);
        executor.executeSlice(REACT_VM_ID, id, 1, maxAmountIn);
    }

    function testFuzzReactiveHeartbeatRespectsMaxSlices(uint8 orderCountRaw, uint8 maxSlicesRaw, uint32 intervalRaw) public {
        uint256 orderCount = bound(uint256(orderCountRaw), 1, 16);
        uint256 maxSlices = bound(uint256(maxSlicesRaw), 1, 8);
        uint256 interval = bound(uint256(intervalRaw), 1, 600);
        vm.warp(10_000);

        TWAMMReactive reactive = new TWAMMReactive(
            SERVICE_SENTINEL,
            block.chainid,
            block.chainid,
            hook,
            ping,
            engineAddr,
            executorAddr,
            300_000,
            maxSlices
        );

        for (uint256 i = 0; i < orderCount; i++) {
            bytes32 id = keccak256(abi.encodePacked("fuzz-order", i));
            reactive.react(_orderCreatedLog(id, block.timestamp - interval - 1, block.timestamp + 3600, interval));
        }

        vm.recordLogs();
        reactive.react(_record(hook, reactive.HEARTBEAT_TOPIC(), uint256(poolA), 0, 0, bytes("")));

        Vm.Log[] memory logs = vm.getRecordedLogs();
        uint256 expectedSlices = orderCount < maxSlices ? orderCount : maxSlices;
        assertEq(logs.length, expectedSlices * 2);
    }

    function testFuzzReactiveNoEmissionBeforeStart(uint8 orderCountRaw, uint32 intervalRaw, uint32 startOffsetRaw) public {
        uint256 orderCount = bound(uint256(orderCountRaw), 1, 12);
        uint256 interval = bound(uint256(intervalRaw), 1, 600);
        uint256 startOffset = bound(uint256(startOffsetRaw), 1, 1 days);
        vm.warp(20_000);

        TWAMMReactive reactive = new TWAMMReactive(
            SERVICE_SENTINEL,
            block.chainid,
            block.chainid,
            hook,
            ping,
            engineAddr,
            executorAddr,
            300_000,
            5
        );

        for (uint256 i = 0; i < orderCount; i++) {
            bytes32 id = keccak256(abi.encodePacked("future-order", i));
            reactive.react(_orderCreatedLog(id, block.timestamp + startOffset, block.timestamp + startOffset + 3600, interval));
        }

        vm.recordLogs();
        reactive.react(_record(ping, reactive.PING_TOPIC(), uint256(poolA), 0, 0, bytes("")));
        Vm.Log[] memory logs = vm.getRecordedLogs();
        assertEq(logs.length, 0);
    }

    function testFuzzMathDueAndProgressBounds(uint128 totalAmount, uint128 executedAmountRaw, uint32 duration, uint32 elapsedRaw)
        public
        pure
    {
        uint256 total = uint256(totalAmount);
        if (total == 0) total = 1;

        uint256 executed = uint256(executedAmountRaw) % (total + 1);
        uint256 dur = uint256(duration);
        if (dur == 0) dur = 1;

        uint256 start = 1_000;
        uint256 end = start + dur;
        uint256 elapsed = uint256(elapsedRaw) % (dur + 1);
        uint256 ts = start + elapsed;

        uint256 due = TWAMMMath.dueAmount(total, executed, start, end, ts);
        uint256 remaining = TWAMMMath.remainingAmount(total, executed);
        uint256 progress = TWAMMMath.executionProgressBps(total, executed);

        assertLe(due, remaining);
        assertLe(progress, 10_000);
    }
}

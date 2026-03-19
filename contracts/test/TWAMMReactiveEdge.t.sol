// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";
import {Vm} from "forge-std/Vm.sol";

import {TWAMMReactive} from "../src/TWAMMReactive.sol";
import {IReactive} from "../src/reactive/interfaces/IReactive.sol";
import {MockSystemContract} from "./mocks/MockSystemContract.sol";

contract TWAMMReactiveEdgeTest is Test {
    address internal constant SERVICE_SENTINEL = 0x0000000000000000000000000000000000fffFfF;
    uint256 internal constant ORDER_CREATED_TOPIC =
        uint256(keccak256("OrderCreated(bytes32,address,bytes32,address,address,uint256,uint256,uint256,uint256)"));

    address internal hook = address(0x1111);
    address internal ping = address(0x2222);
    address internal engine = address(0x3333);
    address internal executor = address(0x4444);

    bytes32 internal order1 = keccak256("order-1");
    bytes32 internal order2 = keccak256("order-2");
    bytes32 internal poolA = keccak256("pool-a");
    bytes32 internal poolB = keccak256("pool-b");

    function _record(
        address emitter,
        uint256 topic0,
        uint256 topic1,
        uint256 topic2,
        uint256 topic3,
        bytes memory data
    ) internal view returns (IReactive.LogRecord memory rec) {
        rec = IReactive.LogRecord({
            chain_id: block.chainid,
            _contract: emitter,
            topic_0: topic0,
            topic_1: topic1,
            topic_2: topic2,
            topic_3: topic3,
            data: data,
            block_number: block.number,
            op_code: 0,
            block_hash: uint256(blockhash(block.number - 1)),
            tx_hash: 0,
            log_index: 0
        });
    }

    function _orderCreatedLog(bytes32 orderId, bytes32 poolId, uint256 startTime, uint256 endTime, uint256 interval)
        internal
        view
        returns (IReactive.LogRecord memory)
    {
        bytes memory data = abi.encode(address(0xAAA1), address(0xAAA2), 1_000e18, startTime, endTime, interval);
        return _record(
            engine,
            ORDER_CREATED_TOPIC,
            uint256(orderId),
            uint256(uint160(address(this))),
            uint256(poolId),
            data
        );
    }

    function _newReactive(uint64 gasLimit, uint256 maxSlices) internal returns (TWAMMReactive) {
        return new TWAMMReactive(
            SERVICE_SENTINEL,
            block.chainid,
            block.chainid,
            hook,
            ping,
            engine,
            executor,
            gasLimit,
            maxSlices
        );
    }

    function testConstructorValidations() public {
        vm.expectRevert(TWAMMReactive.InvalidConfiguration.selector);
        new TWAMMReactive(address(0), block.chainid, block.chainid, hook, ping, engine, executor, 300_000, 1);

        vm.expectRevert(TWAMMReactive.InvalidConfiguration.selector);
        new TWAMMReactive(SERVICE_SENTINEL, block.chainid, block.chainid, address(0), ping, engine, executor, 300_000, 1);

        vm.expectRevert(TWAMMReactive.InvalidConfiguration.selector);
        new TWAMMReactive(SERVICE_SENTINEL, block.chainid, block.chainid, hook, ping, engine, executor, 99_999, 1);

        vm.expectRevert(TWAMMReactive.InvalidConfiguration.selector);
        new TWAMMReactive(SERVICE_SENTINEL, block.chainid, block.chainid, hook, ping, engine, executor, 300_000, 0);
    }

    function testConstructorSubscribesWhenNotVm() public {
        MockSystemContract mockService = new MockSystemContract();

        // Force vm=false branch by etching non-empty code at the service sentinel.
        vm.etch(SERVICE_SENTINEL, address(mockService).code);

        TWAMMReactive reactive = new TWAMMReactive(
            address(mockService),
            block.chainid,
            block.chainid,
            hook,
            ping,
            engine,
            executor,
            300_000,
            2
        );

        assertEq(mockService.subscribeCount(), 6);
        assertEq(reactive.maxSlicesPerHeartbeat(), 2);
        assertTrue(reactive.subscriptionsActive());
        assertEq(reactive.subscriptionsBitmap(), 63);
        assertEq(reactive.owner(), address(this));
    }

    function testConstructorSoftSubscribeFailureDoesNotRevert() public {
        MockSystemContract mockService = new MockSystemContract();
        mockService.setFailSubscribe(true);

        vm.etch(SERVICE_SENTINEL, address(mockService).code);

        TWAMMReactive reactive = new TWAMMReactive(
            address(mockService),
            block.chainid,
            block.chainid,
            hook,
            ping,
            engine,
            executor,
            300_000,
            2
        );

        assertEq(mockService.subscribeCount(), 0);
        assertFalse(reactive.subscriptionsActive());
        assertEq(reactive.pendingSubscriptions(), 6);
    }

    function testActivateSubscriptionsAuthAndStrictRetry() public {
        MockSystemContract mockService = new MockSystemContract();
        mockService.setFailSubscribe(true);
        vm.etch(SERVICE_SENTINEL, address(mockService).code);

        TWAMMReactive reactive = new TWAMMReactive(
            address(mockService),
            block.chainid,
            block.chainid,
            hook,
            ping,
            engine,
            executor,
            300_000,
            2
        );
        assertFalse(reactive.subscriptionsActive());

        vm.prank(address(0xBEEF));
        vm.expectRevert(TWAMMReactive.UnauthorizedActivator.selector);
        reactive.activateSubscriptions();

        vm.expectRevert();
        reactive.activateSubscriptions();

        mockService.setFailSubscribe(false);
        reactive.activateSubscriptions();
        assertTrue(reactive.subscriptionsActive());
        assertEq(mockService.subscribeCount(), 6);
    }

    function testRetryPendingSubscriptionsPartialThenComplete() public {
        MockSystemContract mockService = new MockSystemContract();
        mockService.setFailTopic(uint256(keccak256("TWAMMHeartbeat(bytes32,address,uint256,uint256)")), true);
        vm.etch(SERVICE_SENTINEL, address(mockService).code);

        TWAMMReactive reactive = new TWAMMReactive(
            address(mockService),
            block.chainid,
            block.chainid,
            hook,
            ping,
            engine,
            executor,
            300_000,
            2
        );

        assertFalse(reactive.subscriptionsActive());
        assertEq(mockService.subscribeCount(), 5);
        assertEq(reactive.pendingSubscriptions(), 1);

        (uint256 attempted, uint256 succeeded, uint256 pending) = reactive.retryPendingSubscriptions(1);
        assertEq(attempted, 1);
        assertEq(succeeded, 0);
        assertEq(pending, 1);

        mockService.setFailTopic(uint256(keccak256("TWAMMHeartbeat(bytes32,address,uint256,uint256)")), false);
        (attempted, succeeded, pending) = reactive.retryPendingSubscriptions(1);
        assertEq(attempted, 1);
        assertEq(succeeded, 1);
        assertEq(pending, 0);
        assertTrue(reactive.subscriptionsActive());
        assertEq(mockService.subscribeCount(), 6);
    }

    function testRetryPendingSubscriptionsValidationAndAuth() public {
        MockSystemContract mockService = new MockSystemContract();
        mockService.setFailSubscribe(true);
        vm.etch(SERVICE_SENTINEL, address(mockService).code);

        TWAMMReactive reactive = new TWAMMReactive(
            address(mockService),
            block.chainid,
            block.chainid,
            hook,
            ping,
            engine,
            executor,
            300_000,
            2
        );

        vm.expectRevert(TWAMMReactive.InvalidRetryLimit.selector);
        reactive.retryPendingSubscriptions(0);

        vm.prank(address(0xBEEF));
        vm.expectRevert(TWAMMReactive.UnauthorizedActivator.selector);
        reactive.retryPendingSubscriptions(1);
    }

    function testRetryPendingSubscriptionsSkipsAlreadyActiveSlots() public {
        MockSystemContract mockService = new MockSystemContract();
        mockService.setFailTopic(uint256(keccak256("TWAMMHeartbeat(bytes32,address,uint256,uint256)")), true);
        mockService.setFailTopic(uint256(keccak256("SliceExecuted(bytes32,uint64,uint256,uint256,uint256,uint256)")), true);
        vm.etch(SERVICE_SENTINEL, address(mockService).code);

        TWAMMReactive reactive = new TWAMMReactive(
            address(mockService),
            block.chainid,
            block.chainid,
            hook,
            ping,
            engine,
            executor,
            300_000,
            2
        );

        assertEq(reactive.pendingSubscriptions(), 2);

        (uint256 attempted, uint256 succeeded, uint256 pending) = reactive.retryPendingSubscriptions(6);
        assertEq(attempted, 2);
        assertEq(succeeded, 0);
        assertEq(pending, 2);
        assertFalse(reactive.subscriptionsActive());
    }

    function testActivateSubscriptionsRevertsOnVmInstance() public {
        TWAMMReactive reactive = _newReactive(300_000, 1);
        vm.expectRevert(bytes4(keccak256("ReactiveNetworkOnly()")));
        reactive.activateSubscriptions();

        vm.expectRevert(bytes4(keccak256("ReactiveNetworkOnly()")));
        reactive.retryPendingSubscriptions(1);
    }

    function testSubscriptionStatusAndNoopActivationWhenAlreadyActive() public {
        MockSystemContract mockService = new MockSystemContract();
        vm.etch(SERVICE_SENTINEL, address(mockService).code);

        TWAMMReactive reactive = new TWAMMReactive(
            address(mockService),
            block.chainid,
            block.chainid,
            hook,
            ping,
            engine,
            executor,
            300_000,
            2
        );

        (address source, uint256 topic0, bool active) = reactive.subscriptionStatus(0);
        assertEq(source, hook);
        assertEq(topic0, reactive.HEARTBEAT_TOPIC());
        assertTrue(active);

        vm.expectRevert(TWAMMReactive.InvalidSubscriptionIndex.selector);
        reactive.subscriptionStatus(6);

        reactive.activateSubscriptions();
        assertEq(mockService.subscribeCount(), 6);
    }

    function testReactIgnoresUnknownEventsAndInactiveSliceObserve() public {
        TWAMMReactive reactive = _newReactive(300_000, 2);

        IReactive.LogRecord memory unknownLog = _record(address(0xDEAD), 123, 456, 0, 0, bytes(""));
        reactive.react(unknownLog);
        assertEq(reactive.activeOrderCount(), 0);

        IReactive.LogRecord memory inactiveSlice =
            _record(engine, reactive.SLICE_EXECUTED_TOPIC(), uint256(order1), 1, 0, bytes(""));
        reactive.react(inactiveSlice);
    }

    function testTrackOrderDoesNotDuplicateIndex() public {
        TWAMMReactive reactive = _newReactive(300_000, 2);

        reactive.react(_orderCreatedLog(order1, poolA, block.timestamp, block.timestamp + 3600, 60));
        reactive.react(_orderCreatedLog(order1, poolA, block.timestamp, block.timestamp + 3600, 60));

        assertEq(reactive.activeOrderCount(), 1);
    }

    function testUntrackOrderCoversSwapAndNoSwapPaths() public {
        TWAMMReactive reactive = _newReactive(300_000, 5);

        reactive.react(_orderCreatedLog(order1, poolA, block.timestamp, block.timestamp + 1000, 60));
        reactive.react(_orderCreatedLog(order2, poolA, block.timestamp, block.timestamp + 1000, 60));
        assertEq(reactive.activeOrderCount(), 2);

        // idx != last path
        reactive.react(_record(engine, reactive.ORDER_COMPLETED_TOPIC(), uint256(order1), 0, 0, bytes("")));
        assertEq(reactive.activeOrderCount(), 1);

        // idx == last path
        reactive.react(_record(engine, reactive.ORDER_CANCELLED_TOPIC(), uint256(order2), 0, 0, bytes("")));
        assertEq(reactive.activeOrderCount(), 0);

        // inactive untrack path
        reactive.react(_record(engine, reactive.ORDER_CANCELLED_TOPIC(), uint256(order2), 0, 0, bytes("")));
    }

    function testHeartbeatCoversSkipBranchesAndEmit() public {
        TWAMMReactive reactive = _newReactive(300_000, 1);

        // pool mismatch skip
        reactive.react(_orderCreatedLog(order1, poolA, block.timestamp, block.timestamp + 3600, 60));
        vm.recordLogs();
        reactive.react(_record(hook, reactive.HEARTBEAT_TOPIC(), uint256(poolB), 0, 0, bytes("")));
        Vm.Log[] memory logsMismatch = vm.getRecordedLogs();
        assertEq(logsMismatch.length, 0);

        // start time not reached skip
        reactive.react(_orderCreatedLog(order2, poolA, block.timestamp + 600, block.timestamp + 3600, 60));
        vm.recordLogs();
        reactive.react(_record(hook, reactive.HEARTBEAT_TOPIC(), uint256(poolA), 0, 0, bytes("")));
        Vm.Log[] memory logsStart = vm.getRecordedLogs();
        assertEq(logsStart.length, 2); // order1 emits callback + executionRequested once because maxSlices=1

        // interval not elapsed skip for already scheduled order1
        vm.recordLogs();
        reactive.react(_record(hook, reactive.HEARTBEAT_TOPIC(), uint256(poolA), 0, 0, bytes("")));
        Vm.Log[] memory logsInterval = vm.getRecordedLogs();
        assertEq(logsInterval.length, 0);

        // after interval elapsed and using ping topic
        vm.warp(block.timestamp + 61);
        vm.recordLogs();
        reactive.react(_record(ping, reactive.PING_TOPIC(), uint256(poolA), 0, 0, bytes("")));
        Vm.Log[] memory logsPing = vm.getRecordedLogs();
        assertEq(logsPing.length, 2);
    }

    function testObserveSliceUpdatesNonceAndTimestamp() public {
        TWAMMReactive reactive = _newReactive(300_000, 2);
        reactive.react(_orderCreatedLog(order1, poolA, block.timestamp, block.timestamp + 1000, 60));

        vm.warp(block.timestamp + 10);
        reactive.react(_record(engine, reactive.SLICE_EXECUTED_TOPIC(), uint256(order1), 7, 0, bytes("")));

        (, , , , uint256 lastScheduledTime, uint64 nextNonce, bool active) = reactive.trackedOrders(order1);
        assertEq(nextNonce, 8);
        assertEq(lastScheduledTime, block.timestamp);
        assertTrue(active);
    }
}

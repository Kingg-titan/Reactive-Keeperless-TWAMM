// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";
import {Vm} from "forge-std/Vm.sol";

import {TWAMMReactive} from "../src/TWAMMReactive.sol";
import {IReactive} from "../src/reactive/interfaces/IReactive.sol";

contract TWAMMReactiveTest is Test {
    TWAMMReactive internal reactive;

    address internal service = address(0x0000000000000000000000000000000000fffFfF);
    address internal hook = address(0x1111);
    address internal ping = address(0x2222);
    address internal engine = address(0x3333);
    address internal executor = address(0x4444);

    bytes32 internal orderId = keccak256("order-1");
    bytes32 internal poolId = keccak256("pool-1");

    function setUp() public {
        reactive = new TWAMMReactive(
            service,
            block.chainid,
            block.chainid,
            hook,
            ping,
            engine,
            executor,
            300_000,
            2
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

    function testTracksOrderFromOrderCreatedEvent() public {
        bytes memory data = abi.encode(
            address(0xAAA1),
            address(0xAAA2),
            1_000e18,
            block.timestamp,
            block.timestamp + 1 hours,
            60
        );

        IReactive.LogRecord memory logRecord = _record(
            engine,
            reactive.ORDER_CREATED_TOPIC(),
            uint256(orderId),
            uint256(uint160(address(this))),
            uint256(poolId),
            data
        );

        reactive.react(logRecord);

        (bytes32 trackedPoolId, uint256 startTime, uint256 endTime, uint256 interval,, uint64 nonce, bool active) =
            reactive.trackedOrders(orderId);

        assertEq(trackedPoolId, poolId);
        assertEq(startTime, block.timestamp);
        assertEq(endTime, block.timestamp + 1 hours);
        assertEq(interval, 60);
        assertEq(nonce, 1);
        assertTrue(active);
    }

    function testHeartbeatEmitsCallbackForDueOrder() public {
        testTracksOrderFromOrderCreatedEvent();

        vm.warp(block.timestamp + 61);

        IReactive.LogRecord memory heartbeat = _record(
            hook,
            reactive.HEARTBEAT_TOPIC(),
            uint256(poolId),
            0,
            0,
            abi.encode(block.timestamp)
        );

        vm.recordLogs();
        reactive.react(heartbeat);
        Vm.Log[] memory logs = vm.getRecordedLogs();

        bool callbackFound;
        for (uint256 i = 0; i < logs.length; i++) {
            if (logs[i].topics.length > 0 && logs[i].topics[0] == keccak256("Callback(uint256,address,uint64,bytes)")) {
                callbackFound = true;
                break;
            }
        }

        assertTrue(callbackFound);
    }

    function testUntracksOrderOnCompletionEvent() public {
        testTracksOrderFromOrderCreatedEvent();

        IReactive.LogRecord memory completed = _record(
            engine,
            reactive.ORDER_COMPLETED_TOPIC(),
            uint256(orderId),
            uint256(uint160(address(this))),
            0,
            abi.encode(uint64(2), block.timestamp)
        );

        reactive.react(completed);

        (,,,,,, bool active) = reactive.trackedOrders(orderId);
        assertFalse(active);
    }
}

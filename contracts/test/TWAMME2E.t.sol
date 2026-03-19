// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";

import {TWAMMEngine} from "../src/TWAMMEngine.sol";
import {TWAMMExecutor} from "../src/TWAMMExecutor.sol";
import {TWAMMReactive} from "../src/TWAMMReactive.sol";
import {IReactive} from "../src/reactive/interfaces/IReactive.sol";
import {MockERC20} from "./mocks/MockERC20.sol";

contract TWAMME2ETest is Test {
    TWAMMEngine internal engine;
    TWAMMExecutor internal executor;
    TWAMMReactive internal reactive;

    MockERC20 internal tokenIn;
    MockERC20 internal tokenOut;

    address internal owner = address(0xA11CE);
    address internal callbackProxy = address(0xBEEF);
    address internal reactVmId = address(this);

    address internal hookAddr = address(0x1111);
    address internal pingAddr = address(0x2222);

    address internal user = address(0xCAFE);

    bytes32 internal poolId = keccak256("pool-e2e");
    bytes32 internal orderId;

    function setUp() public {
        engine = new TWAMMEngine(owner, owner);
        executor = new TWAMMExecutor(owner, callbackProxy, reactVmId, engine);

        vm.prank(owner);
        engine.setExecutor(address(executor));

        reactive = new TWAMMReactive(
            address(0x0000000000000000000000000000000000fffFfF),
            block.chainid,
            block.chainid,
            hookAddr,
            pingAddr,
            address(engine),
            address(executor),
            300_000,
            1
        );

        tokenIn = new MockERC20("Token In", "TIN", 18);
        tokenOut = new MockERC20("Token Out", "TOUT", 18);
        tokenIn.mint(user, 1_000_000e18);

        vm.startPrank(user);
        tokenIn.approve(address(engine), type(uint256).max);
        orderId = engine.createOrder(
            poolId,
            address(tokenIn),
            address(tokenOut),
            1_000e18,
            block.timestamp,
            block.timestamp + 600,
            60
        );
        vm.stopPrank();

        _feedOrderCreated();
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

    function _feedOrderCreated() internal {
        bytes memory data = abi.encode(
            address(tokenIn),
            address(tokenOut),
            1_000e18,
            block.timestamp,
            block.timestamp + 600,
            60
        );

        IReactive.LogRecord memory orderCreated = _record(
            address(engine),
            reactive.ORDER_CREATED_TOPIC(),
            uint256(orderId),
            uint256(uint160(user)),
            uint256(poolId),
            data
        );

        reactive.react(orderCreated);
    }

    function _feedHeartbeatAndExecute(uint64 expectedNonce) internal {
        IReactive.LogRecord memory heartbeat = _record(
            hookAddr,
            reactive.HEARTBEAT_TOPIC(),
            uint256(poolId),
            0,
            0,
            abi.encode(block.timestamp)
        );

        reactive.react(heartbeat);

        vm.prank(callbackProxy);
        executor.executeSlice(reactVmId, orderId, expectedNonce, type(uint256).max);

        IReactive.LogRecord memory sliceObserved = _record(
            address(engine),
            reactive.SLICE_EXECUTED_TOPIC(),
            uint256(orderId),
            expectedNonce,
            0,
            abi.encode(0, 0, 0, block.timestamp)
        );
        reactive.react(sliceObserved);
    }

    function testEndToEndLifecycleProgressesToCompletion() public {
        uint256 t0 = block.timestamp;

        vm.warp(t0 + 120);
        _feedHeartbeatAndExecute(1);

        vm.warp(t0 + 240);
        _feedHeartbeatAndExecute(2);

        vm.warp(t0 + 600);
        _feedHeartbeatAndExecute(3);

        (TWAMMEngine.TWAMMOrder memory order,) = engine.getOrder(orderId);
        assertEq(order.executedAmount, order.totalAmount);
        assertEq(uint256(order.status), uint256(TWAMMEngine.OrderStatus.Completed));
    }
}

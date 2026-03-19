// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IERC20Minimal} from "./interfaces/IERC20Minimal.sol";
import {ITWAMMEngine} from "./interfaces/ITWAMMEngine.sol";
import {TWAMMMath} from "./libraries/TWAMMMath.sol";
import {TimeUtils} from "./libraries/TimeUtils.sol";
import {ReentrancyLock} from "./base/ReentrancyLock.sol";

contract TWAMMEngine is ITWAMMEngine, ReentrancyLock {
    using TWAMMMath for uint256;

    enum OrderStatus {
        None,
        Active,
        Cancelled,
        Completed
    }

    struct TWAMMOrder {
        bytes32 orderId;
        address user;
        bytes32 poolId;
        address tokenIn;
        address tokenOut;
        uint256 totalAmount;
        uint256 executedAmount;
        uint256 startTime;
        uint256 endTime;
        uint256 sliceInterval;
        uint256 lastExecutionTime;
        OrderStatus status;
    }

    struct ExecutionState {
        uint64 sliceNonce;
        bytes32 lastCallbackHash;
        uint256 lastCallbackTime;
        uint64 totalSlicesExecuted;
    }

    error ZeroAddress();
    error InvalidAmount();
    error InvalidTiming();
    error InvalidInterval();
    error InvalidOrderStatus();
    error Unauthorized();
    error InvalidSliceNonce();
    error SliceIntervalNotMet();
    error SliceNotDue();
    error TransferFailed();

    event ExecutorUpdated(address indexed oldExecutor, address indexed newExecutor);
    event OwnerUpdated(address indexed oldOwner, address indexed newOwner);

    event OrderCreated(
        bytes32 indexed orderId,
        address indexed user,
        bytes32 indexed poolId,
        address tokenIn,
        address tokenOut,
        uint256 totalAmount,
        uint256 startTime,
        uint256 endTime,
        uint256 sliceInterval
    );

    event OrderCancelled(
        bytes32 indexed orderId,
        address indexed user,
        uint64 finalNonce,
        uint256 timestamp
    );

    event SliceExecuted(
        bytes32 indexed orderId,
        uint64 indexed sliceNonce,
        uint256 sliceAmount,
        uint256 executedAmount,
        uint256 remainingAmount,
        uint256 timestamp
    );

    event OrderCompleted(
        bytes32 indexed orderId,
        address indexed user,
        uint64 finalNonce,
        uint256 timestamp
    );

    event CallbackTracked(bytes32 indexed orderId, bytes32 indexed callbackHash, uint256 timestamp);

    address public owner;
    address public executor;

    uint256 public globalOrderNonce;
    mapping(bytes32 => TWAMMOrder) public orders;
    mapping(bytes32 => ExecutionState) public executionStates;
    mapping(address => uint256) public userOrderNonce;

    constructor(address _owner, address _executor) {
        if (_owner == address(0) || _executor == address(0)) revert ZeroAddress();
        owner = _owner;
        executor = _executor;
    }

    modifier onlyOwner() {
        if (msg.sender != owner) revert Unauthorized();
        _;
    }

    modifier onlyExecutor() {
        if (msg.sender != executor) revert Unauthorized();
        _;
    }

    function setOwner(address newOwner) external onlyOwner {
        if (newOwner == address(0)) revert ZeroAddress();
        emit OwnerUpdated(owner, newOwner);
        owner = newOwner;
    }

    function setExecutor(address newExecutor) external onlyOwner {
        if (newExecutor == address(0)) revert ZeroAddress();
        emit ExecutorUpdated(executor, newExecutor);
        executor = newExecutor;
    }

    function createOrder(
        bytes32 poolId,
        address tokenIn,
        address tokenOut,
        uint256 totalAmount,
        uint256 startTime,
        uint256 endTime,
        uint256 sliceInterval
    ) external nonReentrant returns (bytes32 orderId) {
        if (tokenIn == address(0) || tokenOut == address(0)) revert ZeroAddress();
        if (tokenIn == tokenOut) revert InvalidTiming();
        if (totalAmount == 0) revert InvalidAmount();

        uint256 adjustedStart = startTime < block.timestamp ? block.timestamp : startTime;
        if (endTime <= adjustedStart) revert InvalidTiming();
        if (sliceInterval == 0) revert InvalidInterval();
        if (sliceInterval > endTime - adjustedStart) revert InvalidInterval();

        orderId = keccak256(
            abi.encodePacked(
                msg.sender,
                poolId,
                tokenIn,
                tokenOut,
                totalAmount,
                adjustedStart,
                endTime,
                sliceInterval,
                userOrderNonce[msg.sender]++,
                globalOrderNonce++
            )
        );

        orders[orderId] = TWAMMOrder({
            orderId: orderId,
            user: msg.sender,
            poolId: poolId,
            tokenIn: tokenIn,
            tokenOut: tokenOut,
            totalAmount: totalAmount,
            executedAmount: 0,
            startTime: adjustedStart,
            endTime: endTime,
            sliceInterval: sliceInterval,
            lastExecutionTime: 0,
            status: OrderStatus.Active
        });

        bool ok = IERC20Minimal(tokenIn).transferFrom(msg.sender, address(this), totalAmount);
        if (!ok) revert TransferFailed();

        emit OrderCreated(
            orderId,
            msg.sender,
            poolId,
            tokenIn,
            tokenOut,
            totalAmount,
            adjustedStart,
            endTime,
            sliceInterval
        );
    }

    function cancelOrder(bytes32 orderId) external nonReentrant {
        TWAMMOrder storage order = orders[orderId];
        if (order.status != OrderStatus.Active) revert InvalidOrderStatus();
        if (msg.sender != order.user && msg.sender != owner) revert Unauthorized();

        order.status = OrderStatus.Cancelled;

        uint256 remaining = TWAMMMath.remainingAmount(order.totalAmount, order.executedAmount);
        bool ok = IERC20Minimal(order.tokenIn).transfer(order.user, remaining);
        if (!ok) revert TransferFailed();

        emit OrderCancelled(orderId, order.user, executionStates[orderId].sliceNonce, block.timestamp);
    }

    function executeOrderSlice(bytes32 orderId, uint64 expectedNonce, uint256 timestamp, uint256 maxAmountIn)
        external
        onlyExecutor
        nonReentrant
        returns (uint256 amountIn, uint64 nextNonce, bool completed)
    {
        TWAMMOrder storage order = orders[orderId];
        ExecutionState storage state = executionStates[orderId];

        if (order.status != OrderStatus.Active) revert InvalidOrderStatus();
        if (expectedNonce != state.sliceNonce + 1) revert InvalidSliceNonce();

        if (timestamp < order.startTime) revert SliceNotDue();

        if (!TimeUtils.isIntervalElapsed(order.lastExecutionTime, order.sliceInterval, timestamp)) {
            revert SliceIntervalNotMet();
        }

        uint256 due = TWAMMMath.dueAmount(
            order.totalAmount,
            order.executedAmount,
            order.startTime,
            order.endTime,
            timestamp
        );
        if (due == 0) revert SliceNotDue();

        uint256 remaining = TWAMMMath.remainingAmount(order.totalAmount, order.executedAmount);
        amountIn = TWAMMMath.boundedSlice(due, remaining, maxAmountIn);

        order.executedAmount += amountIn;
        order.lastExecutionTime = timestamp;

        state.sliceNonce = expectedNonce;
        state.totalSlicesExecuted += 1;
        state.lastCallbackTime = timestamp;

        bytes32 callbackHash = keccak256(abi.encode(orderId, expectedNonce, amountIn, timestamp));
        state.lastCallbackHash = callbackHash;

        emit CallbackTracked(orderId, callbackHash, timestamp);

        uint256 postRemaining = TWAMMMath.remainingAmount(order.totalAmount, order.executedAmount);

        emit SliceExecuted(orderId, expectedNonce, amountIn, order.executedAmount, postRemaining, timestamp);

        if (postRemaining == 0) {
            order.status = OrderStatus.Completed;
            emit OrderCompleted(orderId, order.user, state.sliceNonce, timestamp);
        }
        completed = postRemaining == 0;

        nextNonce = state.sliceNonce + 1;
    }

    function getOrder(bytes32 orderId)
        external
        view
        returns (TWAMMOrder memory order, ExecutionState memory execution)
    {
        return (orders[orderId], executionStates[orderId]);
    }

    function computeDueAmount(bytes32 orderId, uint256 timestamp) external view returns (uint256) {
        TWAMMOrder storage order = orders[orderId];
        if (order.status != OrderStatus.Active) {
            return 0;
        }

        return TWAMMMath.dueAmount(order.totalAmount, order.executedAmount, order.startTime, order.endTime, timestamp);
    }

    function progressBps(bytes32 orderId) external view returns (uint256) {
        TWAMMOrder storage order = orders[orderId];
        return TWAMMMath.executionProgressBps(order.totalAmount, order.executedAmount);
    }
}

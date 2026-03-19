// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {AbstractReactive} from "./reactive/abstract/AbstractReactive.sol";
import {IReactive} from "./reactive/interfaces/IReactive.sol";
import {ISystemContract} from "./reactive/interfaces/ISystemContract.sol";
import {ISubscriptionService} from "./reactive/interfaces/ISubscriptionService.sol";
import {PayloadCodec} from "./libraries/PayloadCodec.sol";

contract TWAMMReactive is AbstractReactive {
    struct TrackedOrder {
        bytes32 poolId;
        uint256 startTime;
        uint256 endTime;
        uint256 sliceInterval;
        uint256 lastScheduledTime;
        uint64 nextNonce;
        bool active;
    }

    event ExecutionRequested(
        bytes32 indexed orderId,
        bytes32 indexed poolId,
        uint64 indexed expectedNonce,
        uint256 timestamp,
        uint256 triggerTopic
    );

    event OrderTracked(bytes32 indexed orderId, bytes32 indexed poolId, uint256 startTime, uint256 endTime, uint256 interval);
    event OrderUntracked(bytes32 indexed orderId, uint256 timestamp, uint256 reasonTopic);
    event SliceObserved(bytes32 indexed orderId, uint64 indexed nonce, uint256 timestamp);
    event SubscriptionsActivationAttempt(
        uint256 attempted,
        uint256 succeeded,
        bool subscriptionsActive,
        bool strict,
        address indexed caller
    );
    event SubscriptionAttempt(
        uint8 indexed subscriptionIndex,
        address indexed source,
        uint256 indexed topic0,
        bool success,
        bool strict,
        bytes returnData
    );

    error InvalidConfiguration();
    error UnauthorizedActivator();
    error InvalidSubscriptionIndex();
    error InvalidRetryLimit();
    error SubscriptionActivationFailed(uint8 subscriptionIndex, bytes returnData);

    uint64 public constant MIN_CALLBACK_GAS_LIMIT = 100_000;
    uint256 private constant SUBSCRIPTION_COUNT = 6;
    uint256 private constant ALL_SUBSCRIPTIONS_MASK = (uint256(1) << SUBSCRIPTION_COUNT) - 1;

    uint256 public immutable originChainId;
    uint256 public immutable destinationChainId;
    address public immutable hookAddress;
    address public immutable pingEmitterAddress;
    address public immutable engineAddress;
    address public immutable executorAddress;
    uint64 public immutable callbackGasLimit;
    uint256 public immutable maxSlicesPerHeartbeat;
    address public immutable owner;

    uint256 public constant ORDER_CREATED_TOPIC =
        uint256(keccak256("OrderCreated(bytes32,address,bytes32,address,address,uint256,uint256,uint256,uint256)"));
    uint256 public constant ORDER_CANCELLED_TOPIC =
        uint256(keccak256("OrderCancelled(bytes32,address,uint64,uint256)"));
    uint256 public constant ORDER_COMPLETED_TOPIC =
        uint256(keccak256("OrderCompleted(bytes32,address,uint64,uint256)"));
    uint256 public constant SLICE_EXECUTED_TOPIC =
        uint256(keccak256("SliceExecuted(bytes32,uint64,uint256,uint256,uint256,uint256)"));
    uint256 public constant HEARTBEAT_TOPIC =
        uint256(keccak256("TWAMMHeartbeat(bytes32,address,uint256,uint256)"));
    uint256 public constant PING_TOPIC =
        uint256(keccak256("Ping(bytes32,address,uint256,uint256)"));

    mapping(bytes32 => TrackedOrder) public trackedOrders;
    bytes32[] public activeOrderIds;
    mapping(bytes32 => uint256) private activeOrderIndexPlusOne;
    bool public subscriptionsActive;
    uint256 public subscriptionsBitmap;

    constructor(
        address serviceAddress,
        uint256 _originChainId,
        uint256 _destinationChainId,
        address _hookAddress,
        address _pingEmitterAddress,
        address _engineAddress,
        address _executorAddress,
        uint64 _callbackGasLimit,
        uint256 _maxSlicesPerHeartbeat
    ) payable {
        if (
            serviceAddress == address(0) || _hookAddress == address(0) || _pingEmitterAddress == address(0)
                || _engineAddress == address(0) || _executorAddress == address(0)
        ) {
            revert InvalidConfiguration();
        }
        if (_callbackGasLimit < MIN_CALLBACK_GAS_LIMIT || _maxSlicesPerHeartbeat == 0) {
            revert InvalidConfiguration();
        }

        service = ISystemContract(payable(serviceAddress));

        originChainId = _originChainId;
        destinationChainId = _destinationChainId;
        hookAddress = _hookAddress;
        pingEmitterAddress = _pingEmitterAddress;
        engineAddress = _engineAddress;
        executorAddress = _executorAddress;
        callbackGasLimit = _callbackGasLimit;
        maxSlicesPerHeartbeat = _maxSlicesPerHeartbeat;
        owner = msg.sender;

        if (!vm) {
            (uint256 attempted, uint256 succeeded) = _attemptActivateSubscriptions();
            subscriptionsActive = attempted == succeeded;
            emit SubscriptionsActivationAttempt(attempted, succeeded, subscriptionsActive, false, msg.sender);
        }
    }

    modifier onlyAuthorizedActivator() {
        if (msg.sender != owner && msg.sender != address(service)) revert UnauthorizedActivator();
        _;
    }

    function activateSubscriptions() external rnOnly onlyAuthorizedActivator {
        (uint256 attempted, uint256 succeeded) = _activateSubscriptionsStrict();
        subscriptionsActive = subscriptionsBitmap == ALL_SUBSCRIPTIONS_MASK;
        emit SubscriptionsActivationAttempt(attempted, succeeded, subscriptionsActive, true, msg.sender);
    }

    function retryPendingSubscriptions(uint256 maxAttempts)
        external
        rnOnly
        onlyAuthorizedActivator
        returns (uint256 attempted, uint256 succeeded, uint256 pending)
    {
        if (maxAttempts == 0) revert InvalidRetryLimit();

        for (uint8 i = 0; i < SUBSCRIPTION_COUNT; i++) {
            if (attempted == maxAttempts) break;
            if (_isSubscriptionActive(i)) continue;

            attempted += 1;
            if (_attemptSubscription(i, false)) {
                succeeded += 1;
            }
        }

        subscriptionsActive = subscriptionsBitmap == ALL_SUBSCRIPTIONS_MASK;
        pending = _remainingSubscriptions();
        emit SubscriptionsActivationAttempt(attempted, succeeded, subscriptionsActive, false, msg.sender);
    }

    function pendingSubscriptions() external view returns (uint256) {
        return _remainingSubscriptions();
    }

    function subscriptionStatus(uint8 index) external view returns (address source, uint256 topic0, bool active) {
        (source, topic0) = _subscriptionAt(index);
        active = _isSubscriptionActive(index);
    }

    function react(IReactive.LogRecord calldata log) external vmOnly {
        if (log._contract == engineAddress && log.topic_0 == ORDER_CREATED_TOPIC) {
            _trackOrder(log);
            return;
        }

        if (log._contract == engineAddress && (log.topic_0 == ORDER_CANCELLED_TOPIC || log.topic_0 == ORDER_COMPLETED_TOPIC)) {
            _untrackOrder(bytes32(log.topic_1), log.topic_0);
            return;
        }

        if (log._contract == engineAddress && log.topic_0 == SLICE_EXECUTED_TOPIC) {
            _observeSlice(log);
            return;
        }

        if (log.topic_0 == HEARTBEAT_TOPIC && log._contract == hookAddress) {
            _processHeartbeat(bytes32(log.topic_1), log.topic_0);
            return;
        }

        if (log.topic_0 == PING_TOPIC && log._contract == pingEmitterAddress) {
            _processHeartbeat(bytes32(log.topic_1), log.topic_0);
        }
    }

    function activeOrderCount() external view returns (uint256) {
        return activeOrderIds.length;
    }

    function _attemptActivateSubscriptions() internal returns (uint256 attempted, uint256 succeeded) {
        for (uint8 i = 0; i < SUBSCRIPTION_COUNT; i++) {
            attempted += 1;
            if (_attemptSubscription(i, false)) {
                succeeded += 1;
            }
        }
    }

    function _safeSubscribe(address source, uint256 topic0) internal returns (bool ok, bytes memory returnData) {
        (ok, returnData) = address(service).call(
            abi.encodeWithSelector(
                ISubscriptionService.subscribe.selector,
                originChainId,
                source,
                topic0,
                REACTIVE_IGNORE,
                REACTIVE_IGNORE,
                REACTIVE_IGNORE
            )
        );
    }

    function _activateSubscriptionsStrict() internal returns (uint256 attempted, uint256 succeeded) {
        for (uint8 i = 0; i < SUBSCRIPTION_COUNT; i++) {
            if (_isSubscriptionActive(i)) {
                continue;
            }

            attempted += 1;
            (bool ok, bytes memory returnData) = _attemptSubscriptionWithData(i, true);
            if (!ok) revert SubscriptionActivationFailed(i, returnData);
            succeeded += 1;
        }
    }

    function _attemptSubscription(uint8 index, bool strict) internal returns (bool ok) {
        (ok,) = _attemptSubscriptionWithData(index, strict);
    }

    function _attemptSubscriptionWithData(uint8 index, bool strict) internal returns (bool ok, bytes memory returnData) {
        (address source, uint256 topic0) = _subscriptionAt(index);
        (ok, returnData) = _safeSubscribe(source, topic0);
        if (ok) {
            subscriptionsBitmap |= uint256(1) << index;
        }
        emit SubscriptionAttempt(index, source, topic0, ok, strict, returnData);
    }

    function _subscriptionAt(uint8 index) internal view returns (address source, uint256 topic0) {
        if (index == 0) {
            return (hookAddress, HEARTBEAT_TOPIC);
        }
        if (index == 1) {
            return (pingEmitterAddress, PING_TOPIC);
        }
        if (index == 2) {
            return (engineAddress, ORDER_CREATED_TOPIC);
        }
        if (index == 3) {
            return (engineAddress, ORDER_CANCELLED_TOPIC);
        }
        if (index == 4) {
            return (engineAddress, ORDER_COMPLETED_TOPIC);
        }
        if (index == 5) {
            return (engineAddress, SLICE_EXECUTED_TOPIC);
        }
        revert InvalidSubscriptionIndex();
    }

    function _remainingSubscriptions() internal view returns (uint256 pending) {
        for (uint8 i = 0; i < SUBSCRIPTION_COUNT; i++) {
            if (!_isSubscriptionActive(i)) {
                pending += 1;
            }
        }
    }

    function _isSubscriptionActive(uint8 index) internal view returns (bool) {
        return (subscriptionsBitmap & (uint256(1) << index)) != 0;
    }

    function _trackOrder(IReactive.LogRecord calldata log) internal {
        bytes32 orderId = bytes32(log.topic_1);
        bytes32 poolId = bytes32(log.topic_3);

        (, , , uint256 startTime, uint256 endTime, uint256 sliceInterval) = abi.decode(
            log.data,
            (address, address, uint256, uint256, uint256, uint256)
        );

        TrackedOrder storage tracked = trackedOrders[orderId];

        tracked.poolId = poolId;
        tracked.startTime = startTime;
        tracked.endTime = endTime;
        tracked.sliceInterval = sliceInterval;
        tracked.nextNonce = 1;
        tracked.lastScheduledTime = 0;
        tracked.active = true;

        if (activeOrderIndexPlusOne[orderId] == 0) {
            activeOrderIds.push(orderId);
            activeOrderIndexPlusOne[orderId] = activeOrderIds.length;
        }

        emit OrderTracked(orderId, poolId, startTime, endTime, sliceInterval);
    }

    function _observeSlice(IReactive.LogRecord calldata log) internal {
        bytes32 orderId = bytes32(log.topic_1);
        uint64 nonce = uint64(log.topic_2);

        TrackedOrder storage tracked = trackedOrders[orderId];
        if (!tracked.active) {
            return;
        }

        tracked.nextNonce = nonce + 1;
        tracked.lastScheduledTime = block.timestamp;

        emit SliceObserved(orderId, nonce, block.timestamp);
    }

    function _untrackOrder(bytes32 orderId, uint256 reasonTopic) internal {
        TrackedOrder storage tracked = trackedOrders[orderId];
        if (!tracked.active) {
            return;
        }

        tracked.active = false;

        uint256 indexPlusOne = activeOrderIndexPlusOne[orderId];
        if (indexPlusOne != 0) {
            uint256 idx = indexPlusOne - 1;
            uint256 last = activeOrderIds.length - 1;

            if (idx != last) {
                bytes32 swapped = activeOrderIds[last];
                activeOrderIds[idx] = swapped;
                activeOrderIndexPlusOne[swapped] = indexPlusOne;
            }

            activeOrderIds.pop();
            delete activeOrderIndexPlusOne[orderId];
        }

        emit OrderUntracked(orderId, block.timestamp, reasonTopic);
    }

    function _processHeartbeat(bytes32 poolId, uint256 triggerTopic) internal {
        uint256 emitted;
        uint256 total = activeOrderIds.length;

        for (uint256 i = 0; i < total; i++) {
            if (emitted == maxSlicesPerHeartbeat) {
                break;
            }

            bytes32 orderId = activeOrderIds[i];
            TrackedOrder storage tracked = trackedOrders[orderId];

            if (!tracked.active || tracked.poolId != poolId) {
                continue;
            }
            if (block.timestamp < tracked.startTime) {
                continue;
            }
            if (tracked.lastScheduledTime != 0 && block.timestamp < tracked.lastScheduledTime + tracked.sliceInterval) {
                continue;
            }

            bytes memory payload = PayloadCodec.encodeExecuteSlice(orderId, tracked.nextNonce, type(uint256).max);
            emit Callback(destinationChainId, executorAddress, callbackGasLimit, payload);
            emit ExecutionRequested(orderId, poolId, tracked.nextNonce, block.timestamp, triggerTopic);

            tracked.lastScheduledTime = block.timestamp;
            emitted += 1;
        }
    }
}

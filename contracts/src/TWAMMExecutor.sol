// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ReentrancyLock} from "./base/ReentrancyLock.sol";
import {ITWAMMEngine} from "./interfaces/ITWAMMEngine.sol";

contract TWAMMExecutor is ReentrancyLock {
    error Unauthorized();
    error InvalidReactVmId();
    error DuplicateCallback();
    error ZeroAddress();

    event AllowedReactVmIdUpdated(address indexed oldId, address indexed newId);
    event OwnerUpdated(address indexed oldOwner, address indexed newOwner);
    event CallbackProcessed(
        bytes32 indexed orderId,
        uint64 indexed expectedNonce,
        bytes32 indexed callbackHash,
        uint256 amountIn,
        bool completed,
        uint256 timestamp
    );

    address public owner;
    address public immutable callbackProxy;
    ITWAMMEngine public immutable engine;

    address public allowedReactVmId;
    mapping(bytes32 => bool) public processedCallbacks;

    constructor(address _owner, address _callbackProxy, address _allowedReactVmId, ITWAMMEngine _engine) {
        if (_owner == address(0) || _callbackProxy == address(0) || address(_engine) == address(0)) revert ZeroAddress();
        owner = _owner;
        callbackProxy = _callbackProxy;
        allowedReactVmId = _allowedReactVmId;
        engine = _engine;
    }

    modifier onlyOwner() {
        if (msg.sender != owner) revert Unauthorized();
        _;
    }

    modifier onlyCallbackProxy() {
        if (msg.sender != callbackProxy) revert Unauthorized();
        _;
    }

    function setOwner(address newOwner) external onlyOwner {
        if (newOwner == address(0)) revert ZeroAddress();
        emit OwnerUpdated(owner, newOwner);
        owner = newOwner;
    }

    function setAllowedReactVmId(address newReactVmId) external onlyOwner {
        emit AllowedReactVmIdUpdated(allowedReactVmId, newReactVmId);
        allowedReactVmId = newReactVmId;
    }

    function executeSlice(address reactVmId, bytes32 orderId, uint64 expectedNonce, uint256 maxAmountIn)
        external
        onlyCallbackProxy
        nonReentrant
        returns (uint256 amountIn, uint64 nextNonce, bool completed)
    {
        if (allowedReactVmId != address(0) && reactVmId != allowedReactVmId) revert InvalidReactVmId();

        bytes32 callbackHash = keccak256(msg.data);
        if (processedCallbacks[callbackHash]) revert DuplicateCallback();
        processedCallbacks[callbackHash] = true;

        (amountIn, nextNonce, completed) = engine.executeOrderSlice(orderId, expectedNonce, block.timestamp, maxAmountIn);

        emit CallbackProcessed(orderId, expectedNonce, callbackHash, amountIn, completed, block.timestamp);
    }
}

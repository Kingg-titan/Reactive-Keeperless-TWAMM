// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

interface ITWAMMEngine {
    function executeOrderSlice(bytes32 orderId, uint64 expectedNonce, uint256 timestamp, uint256 maxAmountIn)
        external
        returns (uint256 amountIn, uint64 nextNonce, bool completed);
}

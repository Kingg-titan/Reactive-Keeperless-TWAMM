// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

interface ITWAMMExecutor {
    function executeSlice(address reactVmId, bytes32 orderId, uint64 expectedNonce, uint256 maxAmountIn)
        external
        returns (uint256 amountIn, uint64 nextNonce, bool completed);
}

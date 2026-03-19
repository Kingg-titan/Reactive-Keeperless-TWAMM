// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ITWAMMExecutor} from "../interfaces/ITWAMMExecutor.sol";

library PayloadCodec {
    function encodeExecuteSlice(bytes32 orderId, uint64 expectedNonce, uint256 maxAmountIn)
        internal
        pure
        returns (bytes memory)
    {
        return abi.encodeWithSelector(
            ITWAMMExecutor.executeSlice.selector,
            address(0), // overwritten by Reactive with ReactVM ID
            orderId,
            expectedNonce,
            maxAmountIn
        );
    }
}

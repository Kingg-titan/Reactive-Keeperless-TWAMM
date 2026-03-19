// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {FullMath} from "@uniswap/v4-core/src/libraries/FullMath.sol";
import {TimeUtils} from "./TimeUtils.sol";

library TWAMMMath {
    error InvalidTimeRange();

    function cumulativeTarget(uint256 totalAmount, uint256 startTime, uint256 endTime, uint256 timestamp)
        internal
        pure
        returns (uint256)
    {
        if (endTime <= startTime) revert InvalidTimeRange();
        if (timestamp <= startTime) {
            return 0;
        }
        if (timestamp >= endTime) {
            return totalAmount;
        }

        uint256 elapsed = timestamp - startTime;
        uint256 duration = endTime - startTime;
        return FullMath.mulDiv(totalAmount, elapsed, duration);
    }

    function dueAmount(
        uint256 totalAmount,
        uint256 executedAmount,
        uint256 startTime,
        uint256 endTime,
        uint256 timestamp
    ) internal pure returns (uint256) {
        if (executedAmount >= totalAmount) {
            return 0;
        }

        uint256 target = cumulativeTarget(totalAmount, startTime, endTime, timestamp);
        if (target <= executedAmount) {
            return 0;
        }

        return target - executedAmount;
    }

    function boundedSlice(
        uint256 due,
        uint256 remaining,
        uint256 maxAmountIn
    ) internal pure returns (uint256) {
        uint256 candidate = due;
        if (candidate > remaining) {
            candidate = remaining;
        }
        if (maxAmountIn > 0 && candidate > maxAmountIn) {
            candidate = maxAmountIn;
        }
        return candidate;
    }

    function remainingAmount(uint256 totalAmount, uint256 executedAmount) internal pure returns (uint256) {
        if (executedAmount >= totalAmount) {
            return 0;
        }
        return totalAmount - executedAmount;
    }

    function executionProgressBps(
        uint256 totalAmount,
        uint256 executedAmount
    ) internal pure returns (uint256) {
        if (totalAmount == 0) {
            return 0;
        }
        return FullMath.mulDiv(executedAmount, 10_000, totalAmount);
    }

    function nextDueTimestamp(
        uint256 startTime,
        uint256 endTime,
        uint256 interval,
        uint256 lastExecutionTime
    ) internal pure returns (uint256) {
        if (lastExecutionTime == 0) {
            return startTime;
        }
        uint256 raw = lastExecutionTime + interval;
        return TimeUtils.clampTimestamp(raw, endTime);
    }
}

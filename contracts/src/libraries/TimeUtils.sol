// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

library TimeUtils {
    function clampTimestamp(uint256 timestamp, uint256 upperBound) internal pure returns (uint256) {
        if (timestamp > upperBound) {
            return upperBound;
        }
        return timestamp;
    }

    function isIntervalElapsed(uint256 lastTimestamp, uint256 interval, uint256 currentTimestamp)
        internal
        pure
        returns (bool)
    {
        if (interval == 0) {
            return true;
        }
        if (lastTimestamp == 0) {
            return true;
        }
        return currentTimestamp >= lastTimestamp + interval;
    }
}

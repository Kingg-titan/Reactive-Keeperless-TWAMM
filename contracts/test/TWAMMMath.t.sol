// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";
import {TWAMMMath} from "../src/libraries/TWAMMMath.sol";

contract TWAMMMathTest is Test {
    function testCumulativeTargetAtBounds() public {
        uint256 start = 100;
        uint256 end = 200;
        uint256 total = 1_000e18;

        assertEq(TWAMMMath.cumulativeTarget(total, start, end, start), 0);
        assertEq(TWAMMMath.cumulativeTarget(total, start, end, end), total);
    }

    function testDueAmountLinearGrowth() public {
        uint256 start = 100;
        uint256 end = 200;
        uint256 total = 1_000e18;

        uint256 due = TWAMMMath.dueAmount(total, 0, start, end, 150);
        assertEq(due, 500e18);

        uint256 dueAfterHalfExecuted = TWAMMMath.dueAmount(total, 500e18, start, end, 180);
        assertEq(dueAfterHalfExecuted, 300e18);
    }

    function testBoundedSliceRespectsRemainingAndCap() public {
        assertEq(TWAMMMath.boundedSlice(100, 60, 0), 60);
        assertEq(TWAMMMath.boundedSlice(100, 90, 50), 50);
    }

    function testRemainingAmount() public {
        assertEq(TWAMMMath.remainingAmount(100, 20), 80);
        assertEq(TWAMMMath.remainingAmount(100, 100), 0);
    }
}

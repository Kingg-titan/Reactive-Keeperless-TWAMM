// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";

import {TWAMMEngine} from "../src/TWAMMEngine.sol";
import {TWAMMExecutor} from "../src/TWAMMExecutor.sol";
import {ITWAMMEngine} from "../src/interfaces/ITWAMMEngine.sol";
import {MockERC20} from "./mocks/MockERC20.sol";

contract TWAMMExecutorEdgeTest is Test {
    TWAMMEngine internal engine;
    TWAMMExecutor internal executor;

    MockERC20 internal tokenIn;
    MockERC20 internal tokenOut;

    address internal owner = address(0xA11CE);
    address internal callbackProxy = address(0xC0FFEE);
    address internal reactVmId = address(0xD00D);
    address internal user = address(0xBABE);

    bytes32 internal orderId;

    function setUp() public {
        engine = new TWAMMEngine(owner, owner);
        executor = new TWAMMExecutor(owner, callbackProxy, reactVmId, engine);

        vm.prank(owner);
        engine.setExecutor(address(executor));

        tokenIn = new MockERC20("Token In", "TIN", 18);
        tokenOut = new MockERC20("Token Out", "TOUT", 18);

        tokenIn.mint(user, 1_000_000e18);

        vm.startPrank(user);
        tokenIn.approve(address(engine), type(uint256).max);
        orderId = engine.createOrder(
            bytes32(uint256(55)),
            address(tokenIn),
            address(tokenOut),
            1_000e18,
            block.timestamp,
            block.timestamp + 1 hours,
            5 minutes
        );
        vm.stopPrank();

        vm.warp(block.timestamp + 10 minutes);
    }

    function testConstructorValidation() public {
        vm.expectRevert(TWAMMExecutor.ZeroAddress.selector);
        new TWAMMExecutor(address(0), callbackProxy, reactVmId, engine);

        vm.expectRevert(TWAMMExecutor.ZeroAddress.selector);
        new TWAMMExecutor(owner, address(0), reactVmId, engine);

        vm.expectRevert(TWAMMExecutor.ZeroAddress.selector);
        new TWAMMExecutor(owner, callbackProxy, reactVmId, ITWAMMEngine(address(0)));
    }

    function testSetOwnerValidationAndAuth() public {
        vm.expectRevert(TWAMMExecutor.Unauthorized.selector);
        executor.setOwner(address(1));

        vm.prank(owner);
        vm.expectRevert(TWAMMExecutor.ZeroAddress.selector);
        executor.setOwner(address(0));

        vm.prank(owner);
        executor.setOwner(address(0x1234));
        assertEq(executor.owner(), address(0x1234));
    }

    function testSetAllowedReactVmIdAuthAndZeroBypass() public {
        vm.expectRevert(TWAMMExecutor.Unauthorized.selector);
        executor.setAllowedReactVmId(address(0));

        vm.prank(owner);
        executor.setAllowedReactVmId(address(0));

        vm.prank(callbackProxy);
        executor.executeSlice(address(0x9999), orderId, 1, type(uint256).max);
    }

    function testProcessedCallbackIsRecordedOnSuccess() public {
        vm.prank(callbackProxy);
        executor.executeSlice(reactVmId, orderId, 1, type(uint256).max);

        bytes32 callbackHash = keccak256(
            abi.encodeWithSelector(TWAMMExecutor.executeSlice.selector, reactVmId, orderId, uint64(1), type(uint256).max)
        );
        assertTrue(executor.processedCallbacks(callbackHash));
    }
}

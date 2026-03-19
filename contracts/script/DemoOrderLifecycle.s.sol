// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script} from "forge-std/Script.sol";
import {console2} from "forge-std/console2.sol";

import {MockERC20} from "../test/mocks/MockERC20.sol";
import {TWAMMEngine} from "../src/TWAMMEngine.sol";
import {PingEmitter} from "../src/PingEmitter.sol";

contract DemoOrderLifecycleScript is Script {
    bytes32 internal constant DEFAULT_POOL_ID = keccak256("UNISWAP_V4_TWAMM_DEMO_POOL");

    function run() external {
        uint256 deployerPk = vm.envUint("SEPOLIA_PRIVATE_KEY");
        address deployer = vm.addr(deployerPk);

        address engineAddress = vm.envAddress("TWAMM_ENGINE");
        address pingEmitterAddress = vm.envAddress("PING_EMITTER");

        uint256 totalAmount = vm.envOr("DEMO_TOTAL_AMOUNT", uint256(1_000e18));
        uint256 duration = vm.envOr("DEMO_DURATION", uint256(1 hours));
        uint256 interval = vm.envOr("DEMO_INTERVAL", uint256(5 minutes));

        vm.startBroadcast(deployerPk);

        MockERC20 tokenIn = new MockERC20("Demo Token In", "DTIN", 18);
        MockERC20 tokenOut = new MockERC20("Demo Token Out", "DTOUT", 18);

        tokenIn.mint(deployer, totalAmount * 2);
        tokenIn.approve(engineAddress, type(uint256).max);

        uint256 start = block.timestamp;
        uint256 end = block.timestamp + duration;

        bytes32 orderId = TWAMMEngine(engineAddress).createOrder(
            DEFAULT_POOL_ID,
            address(tokenIn),
            address(tokenOut),
            totalAmount,
            start,
            end,
            interval
        );

        PingEmitter(pingEmitterAddress).ping(DEFAULT_POOL_ID);

        vm.stopBroadcast();

        console2.log("Demo tokenIn:", address(tokenIn));
        console2.log("Demo tokenOut:", address(tokenOut));
        console2.log("Demo orderId:");
        console2.logBytes32(orderId);
        console2.log("Demo poolId:");
        console2.logBytes32(DEFAULT_POOL_ID);
        console2.log("Demo start:", start);
        console2.log("Demo end:", end);
        console2.log("Demo interval:", interval);
    }
}

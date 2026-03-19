// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script} from "forge-std/Script.sol";
import {console2} from "forge-std/console2.sol";

import {TWAMMReactive} from "../src/TWAMMReactive.sol";

contract DeployReactiveScript is Script {
    function run() external {
        uint256 deployerPk = vm.envUint("REACTIVE_PRIVATE_KEY");
        address systemContract = vm.envAddress("REACTIVE_SYSTEM_CONTRACT");

        uint256 originChainId = vm.envUint("ORIGIN_CHAIN_ID");
        uint256 destinationChainId = vm.envUint("DESTINATION_CHAIN_ID");

        address hookAddress = vm.envAddress("TWAMM_HOOK");
        address pingEmitterAddress = vm.envAddress("PING_EMITTER");
        address engineAddress = vm.envAddress("TWAMM_ENGINE");
        address executorAddress = vm.envAddress("TWAMM_EXECUTOR");

        uint64 callbackGasLimit = uint64(vm.envOr("CALLBACK_GAS_LIMIT", uint256(300_000)));
        uint256 maxSlicesPerHeartbeat = vm.envOr("MAX_SLICES_PER_HEARTBEAT", uint256(1));
        uint256 deployValue = vm.envOr("REACTIVE_DEPLOY_VALUE", uint256(0.1 ether));
        bool retryPendingAfterDeploy = vm.envOr("RETRY_PENDING_SUBSCRIPTIONS_AFTER_DEPLOY", true);
        uint256 retryLimit = vm.envOr("SUBSCRIPTION_RETRY_LIMIT", uint256(6));
        bool activateAfterDeploy = vm.envOr("ACTIVATE_SUBSCRIPTIONS_AFTER_DEPLOY", false);

        vm.startBroadcast(deployerPk);

        TWAMMReactive reactive = new TWAMMReactive{value: deployValue}(
            systemContract,
            originChainId,
            destinationChainId,
            hookAddress,
            pingEmitterAddress,
            engineAddress,
            executorAddress,
            callbackGasLimit,
            maxSlicesPerHeartbeat
        );

        if (retryPendingAfterDeploy && !reactive.subscriptionsActive()) {
            reactive.retryPendingSubscriptions(retryLimit);
        }

        if (activateAfterDeploy && !reactive.subscriptionsActive()) {
            reactive.activateSubscriptions();
        }

        vm.stopBroadcast();
        console2.log("TWAMMReactive:", address(reactive));
        console2.log("subscriptionsActive:", reactive.subscriptionsActive());
        console2.log("pendingSubscriptions:", reactive.pendingSubscriptions());
        console2.log("subscriptionsBitmap:", reactive.subscriptionsBitmap());
    }
}

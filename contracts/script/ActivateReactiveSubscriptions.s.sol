// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script} from "forge-std/Script.sol";
import {console2} from "forge-std/console2.sol";

import {TWAMMReactive} from "../src/TWAMMReactive.sol";

contract ActivateReactiveSubscriptionsScript is Script {
    function run() external {
        uint256 deployerPk = vm.envUint("REACTIVE_PRIVATE_KEY");
        address reactiveAddress = vm.envAddress("TWAMM_REACTIVE");
        uint256 retryLimit = vm.envOr("SUBSCRIPTION_RETRY_LIMIT", uint256(6));
        uint256 retryRounds = vm.envOr("SUBSCRIPTION_RETRY_ROUNDS", uint256(1));
        bool strictActivate = vm.envOr("STRICT_ACTIVATE_SUBSCRIPTIONS", false);

        TWAMMReactive reactive = TWAMMReactive(payable(reactiveAddress));

        vm.startBroadcast(deployerPk);

        for (uint256 i = 0; i < retryRounds && !reactive.subscriptionsActive(); i++) {
            reactive.retryPendingSubscriptions(retryLimit);
        }

        if (strictActivate && !reactive.subscriptionsActive()) {
            reactive.activateSubscriptions();
        }

        vm.stopBroadcast();

        console2.log("TWAMMReactive:", reactiveAddress);
        console2.log("subscriptionsActive:", reactive.subscriptionsActive());
        console2.log("pendingSubscriptions:", reactive.pendingSubscriptions());
        console2.log("subscriptionsBitmap:", reactive.subscriptionsBitmap());
    }
}

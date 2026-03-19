// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script} from "forge-std/Script.sol";
import {console2} from "forge-std/console2.sol";

import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {HookMiner} from "@uniswap/v4-periphery/src/utils/HookMiner.sol";

import {TWAMMHook} from "../src/TWAMMHook.sol";
import {TWAMMEngine} from "../src/TWAMMEngine.sol";
import {TWAMMExecutor} from "../src/TWAMMExecutor.sol";
import {PingEmitter} from "../src/PingEmitter.sol";

contract DeploySepoliaScript is Script {
    address internal constant TWAMM_CREATE2_FACTORY = 0x4e59b44847b379578588920cA78FbF26c0B4956C;

    function run() external {
        uint256 deployerPk = vm.envUint("SEPOLIA_PRIVATE_KEY");
        address deployer = vm.addr(deployerPk);

        address poolManagerAddr = vm.envAddress("SEPOLIA_POOL_MANAGER");
        address callbackProxy = vm.envAddress("SEPOLIA_CALLBACK_PROXY");
        address reactVmId = vm.envAddress("REACT_VM_ID");

        vm.startBroadcast(deployerPk);

        bytes memory constructorArgs = abi.encode(IPoolManager(poolManagerAddr));
        uint160 flags = uint160(Hooks.BEFORE_SWAP_FLAG | Hooks.AFTER_SWAP_FLAG);
        (address minedHook, bytes32 salt) =
            HookMiner.find(TWAMM_CREATE2_FACTORY, flags, type(TWAMMHook).creationCode, constructorArgs);

        TWAMMHook hookContract = new TWAMMHook{salt: salt}(IPoolManager(poolManagerAddr));
        require(address(hookContract) == minedHook, "hook address mismatch");

        TWAMMEngine engineContract = new TWAMMEngine(deployer, deployer);
        TWAMMExecutor executorContract = new TWAMMExecutor(deployer, callbackProxy, reactVmId, engineContract);
        engineContract.setExecutor(address(executorContract));

        PingEmitter pingEmitter = new PingEmitter();

        vm.stopBroadcast();

        console2.log("TWAMMHook:", address(hookContract));
        console2.log("TWAMMEngine:", address(engineContract));
        console2.log("TWAMMExecutor:", address(executorContract));
        console2.log("PingEmitter:", address(pingEmitter));
    }
}

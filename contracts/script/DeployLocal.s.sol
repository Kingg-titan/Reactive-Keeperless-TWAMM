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
import {TWAMMReactive} from "../src/TWAMMReactive.sol";
import {PingEmitter} from "../src/PingEmitter.sol";

contract DeployLocalScript is Script {
    address internal constant TWAMM_CREATE2_FACTORY = 0x4e59b44847b379578588920cA78FbF26c0B4956C;
    struct DeployConfig {
        address poolManagerAddr;
        address callbackProxy;
        address serviceAddress;
        uint64 callbackGasLimit;
        uint256 maxSlicesPerHeartbeat;
    }

    function run() external {
        uint256 deployerPk = vm.envOr("PRIVATE_KEY_LOCAL", uint256(0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80));
        address deployer = vm.addr(deployerPk);

        DeployConfig memory cfg = DeployConfig({
            poolManagerAddr: vm.envOr("POOL_MANAGER", address(0x0000000000000000000000000000000000001001)),
            callbackProxy: vm.envOr("CALLBACK_PROXY_LOCAL", address(0x0000000000000000000000000000000000fffFfF)),
            serviceAddress: vm.envOr("SYSTEM_CONTRACT_LOCAL", address(0x0000000000000000000000000000000000fffFfF)),
            callbackGasLimit: uint64(vm.envOr("CALLBACK_GAS_LIMIT", uint256(300_000))),
            maxSlicesPerHeartbeat: vm.envOr("MAX_SLICES_PER_HEARTBEAT", uint256(1))
        });

        vm.startBroadcast(deployerPk);

        bytes memory constructorArgs = abi.encode(IPoolManager(cfg.poolManagerAddr));
        uint160 flags = uint160(Hooks.BEFORE_SWAP_FLAG | Hooks.AFTER_SWAP_FLAG);
        (address minedHook, bytes32 salt) =
            HookMiner.find(TWAMM_CREATE2_FACTORY, flags, type(TWAMMHook).creationCode, constructorArgs);

        TWAMMHook hookContract = new TWAMMHook{salt: salt}(IPoolManager(cfg.poolManagerAddr));
        require(address(hookContract) == minedHook, "hook address mismatch");

        TWAMMEngine engineContract = new TWAMMEngine(deployer, deployer);
        TWAMMExecutor executorContract = new TWAMMExecutor(deployer, cfg.callbackProxy, deployer, engineContract);
        engineContract.setExecutor(address(executorContract));

        PingEmitter pingEmitter = new PingEmitter();
        TWAMMReactive reactive = _deployReactive(
            cfg,
            address(hookContract),
            address(pingEmitter),
            address(engineContract),
            address(executorContract)
        );

        vm.stopBroadcast();

        console2.log("TWAMMHook:", address(hookContract));
        console2.log("TWAMMEngine:", address(engineContract));
        console2.log("TWAMMExecutor:", address(executorContract));
        console2.log("PingEmitter:", address(pingEmitter));
        console2.log("TWAMMReactive:", address(reactive));
    }

    function _deployReactive(
        DeployConfig memory cfg,
        address hookAddress,
        address pingEmitterAddress,
        address engineAddress,
        address executorAddress
    ) internal returns (TWAMMReactive reactive) {
        reactive = new TWAMMReactive(
            cfg.serviceAddress,
            block.chainid,
            block.chainid,
            hookAddress,
            pingEmitterAddress,
            engineAddress,
            executorAddress,
            cfg.callbackGasLimit,
            cfg.maxSlicesPerHeartbeat
        );
    }
}

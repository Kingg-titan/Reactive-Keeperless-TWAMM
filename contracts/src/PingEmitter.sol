// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

contract PingEmitter {
    event Ping(
        bytes32 indexed poolId,
        address indexed caller,
        uint256 timestamp,
        uint256 blockNumber
    );

    function ping(bytes32 poolId) external {
        emit Ping(poolId, msg.sender, block.timestamp, block.number);
    }
}

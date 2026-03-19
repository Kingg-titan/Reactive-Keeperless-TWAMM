// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ISystemContract} from "../../src/reactive/interfaces/ISystemContract.sol";

contract MockSystemContract is ISystemContract {
    struct Subscription {
        uint256 chainId;
        address source;
        uint256 topic0;
        uint256 topic1;
        uint256 topic2;
        uint256 topic3;
    }

    uint256 public subscribeCount;
    uint256 public unsubscribeCount;
    bool public failSubscribe;
    mapping(uint256 => bool) public failTopic;

    mapping(address => uint256) public debts;
    Subscription[] public subscriptions;

    receive() external payable {}

    function debt(address _contract) external view returns (uint256) {
        return debts[_contract];
    }

    function setDebt(address account, uint256 amount) external {
        debts[account] = amount;
    }

    function setFailSubscribe(bool shouldFail) external {
        failSubscribe = shouldFail;
    }

    function setFailTopic(uint256 topic0, bool shouldFail) external {
        failTopic[topic0] = shouldFail;
    }

    function subscribe(
        uint256 chain_id,
        address _contract,
        uint256 topic_0,
        uint256 topic_1,
        uint256 topic_2,
        uint256 topic_3
    ) external {
        if (failSubscribe || failTopic[topic_0]) revert("mock subscribe failure");
        subscribeCount += 1;
        subscriptions.push(Subscription(chain_id, _contract, topic_0, topic_1, topic_2, topic_3));
    }

    function unsubscribe(
        uint256 chain_id,
        address _contract,
        uint256 topic_0,
        uint256 topic_1,
        uint256 topic_2,
        uint256 topic_3
    ) external {
        unsubscribeCount += 1;
        subscriptions.push(Subscription(chain_id, _contract, topic_0, topic_1, topic_2, topic_3));
    }
}

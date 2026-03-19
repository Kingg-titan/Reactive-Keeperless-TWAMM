// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IPayer} from "../interfaces/IPayer.sol";
import {IPayable} from "../interfaces/IPayable.sol";

abstract contract AbstractPayer is IPayer {
    IPayable internal vendor;
    mapping(address => bool) internal authorizedSenders;

    error UnauthorizedSender();
    error InsufficientFunds();
    error TransferFailed();

    modifier authorizedSenderOnly() {
        if (!authorizedSenders[msg.sender]) revert UnauthorizedSender();
        _;
    }

    receive() external payable virtual {}

    function pay(uint256 amount) external authorizedSenderOnly {
        _pay(payable(msg.sender), amount);
    }

    function coverDebt() external {
        uint256 amount = vendor.debt(address(this));
        _pay(payable(address(vendor)), amount);
    }

    function _pay(address payable recipient, uint256 amount) internal {
        if (address(this).balance < amount) revert InsufficientFunds();
        if (amount == 0) return;

        (bool success,) = recipient.call{value: amount}(new bytes(0));
        if (!success) revert TransferFailed();
    }

    function _addAuthorizedSender(address sender) internal {
        authorizedSenders[sender] = true;
    }

    function _removeAuthorizedSender(address sender) internal {
        authorizedSenders[sender] = false;
    }
}

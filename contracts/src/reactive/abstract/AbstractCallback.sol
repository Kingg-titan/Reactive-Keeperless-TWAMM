// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IPayable} from "../interfaces/IPayable.sol";
import {AbstractPayer} from "./AbstractPayer.sol";

abstract contract AbstractCallback is AbstractPayer {
    address internal rvmId;

    error AuthorizedRvmIdOnly();

    constructor(address callbackProxy) {
        rvmId = msg.sender;
        vendor = IPayable(payable(callbackProxy));
        _addAuthorizedSender(callbackProxy);
    }

    modifier rvmIdOnly(address _rvmId) {
        if (rvmId != address(0) && rvmId != _rvmId) revert AuthorizedRvmIdOnly();
        _;
    }
}

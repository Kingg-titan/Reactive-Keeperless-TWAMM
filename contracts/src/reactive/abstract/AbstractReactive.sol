// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IReactive} from "../interfaces/IReactive.sol";
import {ISystemContract} from "../interfaces/ISystemContract.sol";
import {AbstractPayer} from "./AbstractPayer.sol";

abstract contract AbstractReactive is IReactive, AbstractPayer {
    uint256 internal constant REACTIVE_IGNORE =
        0xa65f96fc951c35ead38878e0f0b7a3c744a6f5ccc1476b313353ce31712313ad;

    ISystemContract internal constant SERVICE_ADDR = ISystemContract(payable(0x0000000000000000000000000000000000fffFfF));

    bool internal vm;
    ISystemContract internal service;

    error ReactiveNetworkOnly();
    error ReactVmOnly();

    modifier rnOnly() {
        if (vm) revert ReactiveNetworkOnly();
        _;
    }

    modifier vmOnly() {
        if (!vm) revert ReactVmOnly();
        _;
    }

    constructor() {
        service = SERVICE_ADDR;
        vendor = SERVICE_ADDR;
        _addAuthorizedSender(address(SERVICE_ADDR));
        _detectVm();
    }

    function _detectVm() internal {
        uint256 size;
        assembly {
            size := extcodesize(0x0000000000000000000000000000000000fffFfF)
        }
        vm = size == 0;
    }
}

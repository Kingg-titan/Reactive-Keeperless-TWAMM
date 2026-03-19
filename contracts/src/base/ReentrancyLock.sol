// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

abstract contract ReentrancyLock {
    uint256 private _status;

    error ReentrancyDetected();

    modifier nonReentrant() {
        if (_status == 2) revert ReentrancyDetected();
        _status = 2;
        _;
        _status = 1;
    }

    constructor() {
        _status = 1;
    }
}

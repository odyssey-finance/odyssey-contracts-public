// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

interface IAjnaPoolFactory {
    function deployPool(address collateral_, address quote_, uint256 interestRate_) external returns (address pool_);
}

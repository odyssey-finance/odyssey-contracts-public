// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {ICore} from "src/interfaces/external/ILayerBank.sol";

interface ICoreExt is ICore {
    function owner() external view returns (address);

    function setLABDistributor(address _labDistributor) external;

    function setMarketSupplyCaps(address[] calldata lTokens, uint256[] calldata newSupplyCaps) external;

    function setMarketBorrowCaps(address[] calldata lTokens, uint256[] calldata newBorrowCaps) external;

    function setCollateralFactor(address lToken, uint256 newCollateralFactor) external;
}

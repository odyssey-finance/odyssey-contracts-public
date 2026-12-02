// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Strategy, SwapParams} from "../strategies/Strategy.sol";
import {ProtocolMock} from "./ProtocolMock.sol";
import {Helpers} from "src/libraries/Helpers.sol";

contract ProtocolMockStrategy is Strategy {
    string public constant override NAME = "ProtocolMockStrategy";
    using SafeERC20 for IERC20;

    uint256 public positionId;
    ProtocolMock protocol;

    constructor() {}

    function _setCustomParams(bytes memory customParams_) internal override {
        protocol = abi.decode(customParams_, (ProtocolMock));
    }

    function _push(bytes memory params_) internal override {
        (address _borrowToken, uint256 _amountIn, uint256 _leverageX) = abi.decode(
            params_,
            (address, uint256, uint256)
        );

        ProtocolMock _protocol = protocol;
        IERC20 _asset = asset();
        _amountIn = Helpers.amountOrAllBalanceIfMax(_asset, _amountIn);
        _asset.forceApprove(address(_protocol), _amountIn);
        positionId = _protocol.deployPosition(address(_asset), _borrowToken, _amountIn, _leverageX);
    }

    function deposit(bytes memory params_) public isFeature {
        uint256 _amountIn = abi.decode(params_, (uint256));

        _deposit(_amountIn);
    }

    function _deposit(uint256 amountIn_) internal {
        _depositAsset(amountIn_);
    }

    function withdraw(bytes memory params_) public isFeature {
        uint256 _amountOut = abi.decode(params_, (uint256));
        _withdrawAsset(_amountOut);
    }

    function _depositAsset(uint256 _amount) internal override {
        IERC20 _asset = asset();

        _amount = Helpers.amountOrAllBalanceIfMax(_asset, _amount);
        _asset.forceApprove(address(protocol), _amount);
        protocol.deposit(positionId, _amount);
    }

    function _withdrawAsset(uint256 _amountOut) internal override returns (uint256 _withdrawn) {
        IERC20 _asset = asset();

        uint256 _before = _asset.balanceOf(address(this));
        protocol.withdraw(positionId, _amountOut);
        _withdrawn = _asset.balanceOf(address(this)) - _before;
    }

    function _pull(bytes memory) internal override {
        protocol.closePosition(positionId);
    }

    function _claimAll(
        bytes memory /*params_*/
    ) internal override returns (IERC20[] memory _claimedTokens, uint256[] memory _claimedAmounts) {
        ProtocolMock _protocol = protocol;

        (_claimedTokens, _claimedAmounts) = _protocol.claimable();

        _protocol.claim();
    }

    function _totalAllocated() internal view override returns (uint256) {
        return asset().balanceOf(address(protocol));
    }
}

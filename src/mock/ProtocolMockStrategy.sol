// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Strategy, SwapAggregator, SwapParams} from "../strategies/Strategy.sol";
import {ProtocolMock} from "./ProtocolMock.sol";
import {Helpers} from "src/libraries/Helpers.sol";

contract ProtocolMockStrategy is Strategy {
    using SafeERC20 for IERC20;

    uint256 public positionId;
    ProtocolMock protocol;

    constructor(SwapAggregator swapAggregator_) Strategy(swapAggregator_) {}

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

    function _claimAllAndAllocate(
        SwapParams[] memory swapParams_,
        bytes memory /*extraParams_*/
    ) internal override returns (uint256 _claimedInAssets) {
        ProtocolMock _protocol = protocol;
        (IERC20[] memory _tokens, uint256[] memory _claimable) = _protocol.claimable();
        uint256 _len = swapParams_.length;

        if (_len != _tokens.length) revert InvalidSwapParams();

        // 1. Claim
        _protocol.claim();

        // 2. Swap for `assets`
        IERC20 _asset = asset();

        for (uint256 i; i < _len; ++i) {
            uint256 _claimableAmount = _claimable[i];

            if (_claimableAmount == 0) continue;

            if (swapParams_[i].tokenIn != _tokens[i]) revert InvalidSwapParams();
            if (swapParams_[i].tokenOut != _asset) revert InvalidSwapParams();

            (uint256 _amountIn, uint256 _amountOut) = _swap(swapParams_[i]);

            uint256 _maxDust = (_claimableAmount * MAX_REWARDS_DUST_BPS) / MAX_BPS;

            if (_amountIn < _claimableAmount && _claimableAmount - _amountIn > _maxDust) revert DustTooHigh();

            _claimedInAssets += _amountOut;
        }

        // 3. Allocate
        if (_claimedInAssets > 0) {
            _deposit(_claimedInAssets);
        }
    }

    function _totalAllocated() internal view override returns (uint256) {
        return asset().balanceOf(address(protocol));
    }
}

// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Strategy, SwapAggregator, SwapParams} from "../strategies/Strategy.sol";
import {ERC4626ProtocolMock} from "./ERC4626ProtocolMock.sol";

contract ERC4626StrategyMock is Strategy {
    using SafeERC20 for IERC20;

    ERC4626ProtocolMock vault;

    constructor(SwapAggregator swapAggregator_) Strategy(swapAggregator_) {}

    function _setCustomParams(bytes memory customParams_) internal override {
        vault = abi.decode(customParams_, (ERC4626ProtocolMock));
        require(vault.asset() == address(asset()), "invalid-asset");
    }

    function _push(bytes memory params_) internal override {
        uint256 _amountIn = abi.decode(params_, (uint256));
        _depositAsset(_amountIn);
    }

    function _depositAsset(uint256 amountIn_) internal override {
        asset().approve(address(vault), amountIn_);
        vault.deposit(amountIn_, address(this));
    }

    function _withdrawAsset(uint256 amountOut_) internal override returns (uint256 _withdrawn) {
        IERC20 _asset = asset();
        uint256 _before = _asset.balanceOf(address(this));
        vault.withdraw(amountOut_, address(this), address(this));
        return _asset.balanceOf(address(this)) - _before;
    }

    function _pull(bytes memory params_) internal override {
        uint256 amountOut_ = abi.decode(params_, (uint256));
        _withdrawAsset(amountOut_);
    }

    function _claimAllAndAllocate(
        SwapParams[] memory swapParams_,
        bytes memory /*extraParams_*/
    ) internal override returns (uint256 _claimedInAssets) {
        if (swapParams_.length != 1) revert InvalidSwapParams();

        ERC4626ProtocolMock _vault = vault;
        IERC20 _rewardToken = _vault.rewardToken();

        // 1. Claim
        uint256 _before = _rewardToken.balanceOf(address(this));
        _vault.claim();
        uint256 _claimed = _rewardToken.balanceOf(address(this)) - _before;

        if (_claimed == 0) return 0;

        // 2. Swap for `assets`
        uint256 _amountIn;
        (_amountIn, _claimedInAssets) = _swap(swapParams_[0]);

        if (_amountIn < _claimed && _claimed - _amountIn > (_claimed * MAX_REWARDS_DUST_BPS) / MAX_BPS)
            revert DustTooHigh();

        // 3. Allocate
        if (_claimedInAssets > 0) {
            _depositAsset(_claimedInAssets);
        }
    }

    function _totalAllocated() internal view override returns (uint256) {
        return vault.convertToAssets(vault.balanceOf(address(this)));
    }
}

// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Strategy} from "../strategies/Strategy.sol";
import {ERC4626ProtocolMock} from "./ERC4626ProtocolMock.sol";

contract ERC4626StrategyMock is Strategy {
    string public constant override NAME = "ERC4626StrategyMock";
    using SafeERC20 for IERC20;

    ERC4626ProtocolMock vault;

    constructor() {}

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

    function _claimAll(
        bytes memory /*params_*/
    ) internal override returns (IERC20[] memory _claimedTokens, uint256[] memory _claimedAmounts) {
        ERC4626ProtocolMock _vault = vault;
        IERC20 _rewardToken = _vault.rewardToken();

        uint256 _before = _rewardToken.balanceOf(address(this));
        _vault.claim();
        uint256 _claimed = _rewardToken.balanceOf(address(this)) - _before;

        _claimedTokens = new IERC20[](1);
        _claimedTokens[0] = _rewardToken;

        _claimedAmounts = new uint256[](1);
        _claimedAmounts[0] = _claimed;
    }

    function _totalAllocated() internal view override returns (uint256) {
        return vault.convertToAssets(vault.balanceOf(address(this)));
    }
}

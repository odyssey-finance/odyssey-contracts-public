// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IBorrowToYieldStrategy, IBorrowStrategy} from "src/interfaces/IBorrowToYieldStrategy.sol";
import {IVPool} from "../interfaces/external/IVPool.sol";
import {IComet} from "../interfaces/external/ICompoundV3.sol";
import {Strategy, SwapParams} from "./Strategy.sol";
import {CompoundV3, CompoundV3DelegateCalls} from "src/components/CompoundV3.sol";
import {Vesper, VesperDelegateCalls} from "src/components/Vesper.sol";

contract CompoundV3VesperStrategy is IBorrowToYieldStrategy, Strategy {
    using SafeERC20 for IERC20;
    using CompoundV3DelegateCalls for CompoundV3;
    using VesperDelegateCalls for Vesper;

    string public constant override NAME = "CompoundV3VesperStrategy";
    CompoundV3 public immutable compoundV3;
    Vesper public immutable vesper;

    error InvalidVesperPool();

    /*//////////////////////////////////////////////////////////////
                                STORAGE
    //////////////////////////////////////////////////////////////*/

    /// @custom:storage-location erc7201:odyssey.storage.CompoundV3VesperStrategy
    struct CompoundV3VesperStrategyStorage {
        IERC20 _borrowToken;
        IVPool _vPool;
        IComet _comet;
    }

    bytes32 private constant CompoundV3VesperStrategyStorageLocation =
        keccak256(abi.encode(uint256(keccak256("odyssey.storage.CompoundV2Strategy")) - 1)) & ~bytes32(uint256(0xff));

    function _getCompoundV3VesperStrategyStorage() private pure returns (CompoundV3VesperStrategyStorage storage $) {
        bytes32 location = CompoundV3VesperStrategyStorageLocation;
        assembly {
            $.slot := location
        }
    }

    /*//////////////////////////////////////////////////////////////
                              CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    constructor(CompoundV3 compoundV3_, Vesper vesper_) {
        if (address(compoundV3_) == address(0)) revert AddressIsNull();
        if (address(vesper_) == address(0)) revert AddressIsNull();

        compoundV3 = compoundV3_;
        vesper = vesper_;
    }

    function _quote(address tokenIn_, address tokenOut_, uint256 amountIn_) private view returns (uint256 _amountOut) {
        return compoundV3.quote(comet(), address(tokenIn_), address(tokenOut_), amountIn_);
    }

    /*//////////////////////////////////////////////////////////////
                                 PARAMS
    //////////////////////////////////////////////////////////////*/

    /// @inheritdoc Strategy
    function _setCustomParams(bytes memory _customParams) internal override {
        CompoundV3VesperStrategyStorage storage $ = _getCompoundV3VesperStrategyStorage();

        (IERC20 _borrowToken, IVPool _vPool, IComet _comet) = abi.decode(_customParams, (IERC20, IVPool, IComet));

        if (address(_borrowToken) == address(0)) revert AddressIsNull();
        if (address(_vPool) == address(0)) revert AddressIsNull();
        if (address(_comet) == address(0)) revert AddressIsNull();
        if (address(_borrowToken) != _vPool.token()) revert InvalidVesperPool();

        $._borrowToken = _borrowToken;
        $._vPool = _vPool;
        $._comet = _comet;
    }

    /*//////////////////////////////////////////////////////////////
                               OVERRIDES
    //////////////////////////////////////////////////////////////*/

    /// @inheritdoc Strategy
    function _totalAllocated() internal view override returns (uint256 _assets) {
        IERC20 _asset = asset();
        IComet _comet = comet();

        _assets = _comet.collateralBalanceOf(address(this), address(_asset));

        uint256 _borrowDebt = _comet.borrowBalanceOf(address(this));
        uint256 _borrowDeposit = vesper.underlyingBalance(vPool(), address(this));

        if (_borrowDebt > _borrowDeposit) {
            _assets -= _quote(address(borrowToken()), address(_asset), _borrowDebt - _borrowDeposit);
        } else if (_borrowDebt < _borrowDeposit) {
            _assets += _quote(address(borrowToken()), address(_asset), _borrowDeposit - _borrowDebt);
        }
    }

    /// @inheritdoc Strategy
    function _canTransferOut(IERC20 tokenOut_) internal view override returns (bool) {
        return tokenOut_ != vPool();
    }

    /// @inheritdoc Strategy
    function _depositAsset(uint256 amount_) internal override {
        compoundV3.delegateDeposit(comet(), asset(), amount_);
    }

    /// @inheritdoc Strategy
    function _withdrawAsset(uint256 amount_) internal override returns (uint256 _withdrawn) {
        return compoundV3.delegateWithdraw(comet(), asset(), amount_);
    }

    /// @inheritdoc Strategy
    function _claimAllAndAllocate(
        SwapParams[] memory swapParams_,
        bytes memory /*extraParams_*/
    ) internal override returns (uint256 _claimedInAssets) {
        IComet _comet = comet();

        // 1. Claim
        (address _rewardToken, uint256 _claimed) = compoundV3.delegateClaimAllRewards(_comet);

        if (_claimed == 0) return 0;

        // 2. Swap for `assets`
        _claimedInAssets = _swapRewardsForAssets(swapParams_, IERC20(_rewardToken), _claimed);

        // 3. Allocate
        if (_claimedInAssets > 0) {
            compoundV3.delegateDeposit(_comet, asset(), _claimedInAssets);
        }
    }

    /// @inheritdoc IBorrowStrategy
    function previewBorrowParams(
        bytes memory positionParams_
    ) external view returns (uint256 _collateralFactor, uint256 _interestRate) {
        (bytes memory _genericParams, bytes memory _customParams) = abi.decode(positionParams_, (bytes, bytes));
        IERC20 _asset = abi.decode(_genericParams, (IERC20));
        (, , IComet _comet) = abi.decode(_customParams, (IERC20, IVPool, IComet));

        _collateralFactor = compoundV3.collateralFactorOf(_comet, _asset);
        _interestRate = compoundV3.interestRateOf(_comet);
    }

    /// @inheritdoc IBorrowStrategy
    function ltv() external view override returns (uint256 _ltv) {
        if (!isOpen()) return 0;

        IComet _comet = comet();
        IERC20 _asset = asset();

        uint256 _debt = _comet.borrowBalanceOf(address(this));

        if (_debt == 0) return 0;

        return
            (_quote(address(borrowToken()), address(_asset), _debt) * 1e18) /
            _comet.collateralBalanceOf(address(this), address(_asset));
    }

    /// @inheritdoc IBorrowStrategy
    function collateralFactor() public view override returns (uint256) {
        return compoundV3.collateralFactorOf(comet(), asset());
    }

    /// @inheritdoc IBorrowStrategy
    function interestRate() external view override returns (uint256) {
        return compoundV3.interestRateOf(comet());
    }

    /// @inheritdoc IBorrowStrategy
    function healthFactor() external view override returns (uint256) {
        uint256 _debt = borrowedAmount();
        if (_debt == 0) return type(uint256).max;
        uint256 _debtInAssets = _quote(address(borrowToken()), address(asset()), _debt);
        return (depositedAmount() * collateralFactor()) / _debtInAssets;
    }

    /*//////////////////////////////////////////////////////////////
                                FEATURES
    //////////////////////////////////////////////////////////////*/

    /// @inheritdoc Strategy
    function _push(bytes memory params_) internal override {
        (uint256 _amountIn, uint256 _borrowAmount) = abi.decode(params_, (uint256, uint256));

        IComet _comet = comet();

        compoundV3.delegateDeposit(_comet, asset(), _amountIn);
        compoundV3.delegateBorrow(_comet, borrowToken(), _borrowAmount);
        vesper.delegateDeposit(vPool(), _borrowAmount);
    }

    /// @inheritdoc Strategy
    function _pull(bytes memory params_) internal override {
        (uint256 _vPoolShares, uint256 _withdrawAmount) = abi.decode(params_, (uint256, uint256));

        IERC20 _asset = asset();
        IComet _comet = comet();
        IERC20 _borrowToken = borrowToken();

        uint256 _withdrawn = vesper.delegateWithdraw(vPool(), _vPoolShares);
        compoundV3.delegateRepay(_comet, _borrowToken, _withdrawn);
        compoundV3.delegateWithdraw(_comet, _asset, _withdrawAmount);
    }

    /// @inheritdoc IBorrowStrategy
    function depositAndBorrow(bytes memory params_) external isFeature {
        (uint256 _depositAmount, uint256 _borrowAmount) = abi.decode(params_, (uint256, uint256));

        IComet _comet = comet();
        compoundV3.delegateDeposit(_comet, asset(), _depositAmount);
        compoundV3.delegateBorrow(_comet, borrowToken(), _borrowAmount);
    }

    /// @inheritdoc IBorrowStrategy
    function repayAndWithdraw(bytes memory params_) external isFeature {
        (uint256 _repayAmount, uint256 _withdrawAmount) = abi.decode(params_, (uint256, uint256));

        IComet _comet = comet();
        compoundV3.delegateRepay(_comet, borrowToken(), _repayAmount);
        compoundV3.delegateWithdraw(_comet, asset(), _withdrawAmount);
    }

    /// @inheritdoc IBorrowStrategy
    function deposit(bytes memory params_) external isFeature {
        compoundV3.delegateDeposit({comet_: comet(), tokenIn_: asset(), amount_: abi.decode(params_, (uint256))});
    }

    /// @inheritdoc IBorrowStrategy
    function borrow(bytes memory params_) external isFeature {
        compoundV3.delegateBorrow({
            comet_: comet(),
            borrowToken_: borrowToken(),
            amount_: abi.decode(params_, (uint256))
        });
    }

    /// @inheritdoc IBorrowStrategy
    function repay(bytes memory params_) external isFeature {
        compoundV3.delegateRepay({
            comet_: comet(),
            borrowToken_: borrowToken(),
            amount_: abi.decode(params_, (uint256))
        });
    }

    /// @inheritdoc IBorrowStrategy
    function withdraw(bytes memory params_) external isFeature {
        _withdrawAsset({amount_: abi.decode(params_, (uint256))});
    }

    /// @inheritdoc IBorrowToYieldStrategy
    function withdrawFromYield(bytes memory params_) external isFeature {
        vesper.delegateWithdraw({vPool_: vPool(), shares_: abi.decode(params_, (uint256))});
    }

    /// @inheritdoc IBorrowToYieldStrategy
    function depositToYield(bytes memory params_) external isFeature {
        vesper.delegateDeposit({vPool_: vPool(), amount_: abi.decode(params_, (uint256))});
    }

    /*//////////////////////////////////////////////////////////////
                                GETTERS
    //////////////////////////////////////////////////////////////*/

    function claimableRewards() external returns (address _rewardToken, uint256 _claimableRewards) {
        (_rewardToken, _claimableRewards) = compoundV3.claimableRewards(comet(), address(this));
    }

    /// @inheritdoc IBorrowStrategy
    function borrowToken() public view returns (IERC20) {
        CompoundV3VesperStrategyStorage storage $ = _getCompoundV3VesperStrategyStorage();
        return $._borrowToken;
    }

    function vPool() public view returns (IVPool) {
        CompoundV3VesperStrategyStorage storage $ = _getCompoundV3VesperStrategyStorage();
        return $._vPool;
    }

    function comet() public view returns (IComet) {
        CompoundV3VesperStrategyStorage storage $ = _getCompoundV3VesperStrategyStorage();
        return $._comet;
    }

    /// @inheritdoc IBorrowStrategy
    function depositedAmount() public view returns (uint256) {
        if (!isOpen()) return 0;
        return comet().collateralBalanceOf(address(this), address(asset()));
    }

    /// @inheritdoc IBorrowStrategy
    function borrowedAmount() public view returns (uint256) {
        if (!isOpen()) return 0;
        return comet().borrowBalanceOf(address(this));
    }
}

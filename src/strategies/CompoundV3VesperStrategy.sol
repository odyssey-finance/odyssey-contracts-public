// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IBorrowToYieldStrategy} from "src/interfaces/IBorrowToYieldStrategy.sol";
import {IVPool} from "../interfaces/external/IVPool.sol";
import {IComet} from "../interfaces/external/ICompoundV3.sol";
import {Strategy} from "./Strategy.sol";
import {IMasterOracle} from "src/interfaces/external/IMasterOracle.sol";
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

    function _quoteFromLending(address tokenIn_, address tokenOut_, uint256 amountIn_) private view returns (uint256) {
        return compoundV3.quote(comet(), address(tokenIn_), address(tokenOut_), amountIn_);
    }

    function _quoteFromMarket(address tokenIn_, address tokenOut_, uint256 amountIn_) private view returns (uint256) {
        IMasterOracle _oracle = _masterOracle();
        if (address(_oracle) != address(0)) return _oracle.quote(tokenIn_, tokenOut_, amountIn_);
        return _quoteFromLending(tokenIn_, tokenOut_, amountIn_);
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
        address _asset = address(asset());
        IComet _comet = comet();

        _assets = _comet.collateralBalanceOf(address(this), _asset);

        uint256 _borrowDebt = _comet.borrowBalanceOf(address(this));
        uint256 _borrowDeposit = vesper.underlyingBalance(vPool(), address(this));

        if (_borrowDebt > _borrowDeposit) {
            uint256 _debtInAssets = _quoteFromMarket(address(borrowToken()), _asset, _borrowDebt - _borrowDeposit);
            if (_debtInAssets >= _assets) {
                return 0;
            }

            _assets -= _debtInAssets;
        } else if (_borrowDebt < _borrowDeposit) {
            _assets += _quoteFromMarket(address(borrowToken()), _asset, _borrowDeposit - _borrowDebt);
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
    function _claimAll(
        bytes memory /*params_*/
    ) internal override returns (IERC20[] memory _claimedTokens, uint256[] memory _claimedAmounts) {
        (address _rewardToken, uint256 _claimed) = compoundV3.delegateClaimAllRewards(comet());

        _claimedTokens = new IERC20[](1);
        _claimedTokens[0] = IERC20(_rewardToken);

        _claimedAmounts = new uint256[](1);
        _claimedAmounts[0] = _claimed;
    }

    /// @inheritdoc IBorrowToYieldStrategy
    function previewBorrowParams(
        bytes memory positionParams_
    ) external view returns (uint256 _collateralFactor, uint256 _interestRate, uint256 _minBorrowAmount) {
        (bytes memory _genericParams, bytes memory _customParams) = abi.decode(positionParams_, (bytes, bytes));
        IERC20 _asset = abi.decode(_genericParams, (IERC20));
        (, , IComet _comet) = abi.decode(_customParams, (IERC20, IVPool, IComet));

        _collateralFactor = compoundV3.collateralFactorOf(_comet, _asset);
        _interestRate = compoundV3.interestRateOf(_comet);
        _minBorrowAmount = _comet.baseBorrowMin();
    }

    /// @inheritdoc IBorrowToYieldStrategy
    function ltv() external view override returns (uint256 _ltv) {
        if (!isOpen()) return 0;

        IComet _comet = comet();
        IERC20 _asset = asset();

        uint256 _debt = _comet.borrowBalanceOf(address(this));

        if (_debt == 0) return 0;

        return
            (_quoteFromLending(address(borrowToken()), address(_asset), _debt) * 1e18) /
            _comet.collateralBalanceOf(address(this), address(_asset));
    }

    /// @inheritdoc IBorrowToYieldStrategy
    function collateralFactor() public view override returns (uint256) {
        return compoundV3.collateralFactorOf(comet(), asset());
    }

    /// @inheritdoc IBorrowToYieldStrategy
    function interestRate() external view override returns (uint256) {
        return compoundV3.interestRateOf(comet());
    }

    /// @inheritdoc IBorrowToYieldStrategy
    function healthFactor() external view override returns (uint256) {
        uint256 _debt = borrowedAmount();
        if (_debt == 0) return type(uint256).max;
        uint256 _debtInAssets = _quoteFromLending(address(borrowToken()), address(asset()), _debt);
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

    /// @inheritdoc IBorrowToYieldStrategy
    function depositAndBorrow(uint256 depositAmount_, uint256 borrowAmount_) external isFeature {
        IComet _comet = comet();
        compoundV3.delegateDeposit(_comet, asset(), depositAmount_);
        compoundV3.delegateBorrow(_comet, borrowToken(), borrowAmount_);
    }

    /// @inheritdoc IBorrowToYieldStrategy
    function repayAndWithdraw(uint256 repayAmount_, uint256 withdrawAmount_) external isFeature {
        IComet _comet = comet();
        compoundV3.delegateRepay(_comet, borrowToken(), repayAmount_);
        compoundV3.delegateWithdraw(_comet, asset(), withdrawAmount_);
    }

    /// @inheritdoc IBorrowToYieldStrategy
    function deposit(uint256 amount_) external isFeature {
        compoundV3.delegateDeposit(comet(), asset(), amount_);
    }

    /// @inheritdoc IBorrowToYieldStrategy
    function borrow(uint256 amount_) external isFeature {
        compoundV3.delegateBorrow(comet(), borrowToken(), amount_);
    }

    /// @inheritdoc IBorrowToYieldStrategy
    function repay(uint256 amount_) external isFeature {
        compoundV3.delegateRepay(comet(), borrowToken(), amount_);
    }

    /// @inheritdoc IBorrowToYieldStrategy
    function withdraw(uint256 amount_) external isFeature {
        _withdrawAsset(amount_);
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

    /// @inheritdoc IBorrowToYieldStrategy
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

    /// @inheritdoc IBorrowToYieldStrategy
    function depositedAmount() public view returns (uint256) {
        if (!isOpen()) return 0;
        return comet().collateralBalanceOf(address(this), address(asset()));
    }

    /// @inheritdoc IBorrowToYieldStrategy
    function borrowedAmount() public view returns (uint256) {
        if (!isOpen()) return 0;
        return comet().borrowBalanceOf(address(this));
    }
}

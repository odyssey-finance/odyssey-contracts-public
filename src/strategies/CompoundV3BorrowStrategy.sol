// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {IBorrowStrategy} from "src/interfaces/IBorrowStrategy.sol";
import {IComet} from "../interfaces/external/ICompoundV3.sol";
import {BorrowStrategy} from "./BorrowStrategy.sol";
import {Strategy} from "./Strategy.sol";
import {IMasterOracle} from "src/interfaces/external/IMasterOracle.sol";
import {CompoundV3, CompoundV3DelegateCalls} from "src/components/CompoundV3.sol";

contract CompoundV3BorrowStrategy is BorrowStrategy {
    using SafeERC20 for IERC20;
    using CompoundV3DelegateCalls for CompoundV3;

    string public constant override NAME = "CompoundV3BorrowStrategy";
    CompoundV3 public immutable compoundV3;

    error InvalidCompoundDepositToken();
    error CouldNotBorrow();
    error CouldNotRepay();

    /*//////////////////////////////////////////////////////////////
                                STORAGE
    //////////////////////////////////////////////////////////////*/

    /// @custom:storage-location erc7201:odyssey.storage.CompoundV3BorrowStrategy
    struct CompoundV3BorrowStrategyStorage {
        IComet _comet;
        IERC20 _borrowToken;
    }

    bytes32 private constant CompoundV3BorrowStrategyStorageLocation =
        keccak256(abi.encode(uint256(keccak256("odyssey.storage.CompoundV3BorrowStrategy")) - 1)) &
            ~bytes32(uint256(0xff));

    function _getCompoundV3BorrowStrategyStorage() private pure returns (CompoundV3BorrowStrategyStorage storage $) {
        bytes32 location = CompoundV3BorrowStrategyStorageLocation;
        assembly {
            $.slot := location
        }
    }

    /*//////////////////////////////////////////////////////////////
                              CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    constructor(CompoundV3 compoundV3_) {
        if (address(compoundV3_) == address(0)) revert AddressIsNull();

        compoundV3 = compoundV3_;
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
    function _setCustomParams(bytes memory customParams_) internal override {
        (IComet _comet, IERC20 _borrowToken) = abi.decode(customParams_, (IComet, IERC20));

        if (address(_comet) == address(0)) revert AddressIsNull();
        if (address(_borrowToken) == address(0)) revert AddressIsNull();

        CompoundV3BorrowStrategyStorage storage $ = _getCompoundV3BorrowStrategyStorage();
        $._comet = _comet;
        $._borrowToken = _borrowToken;
    }

    /*//////////////////////////////////////////////////////////////
                              OVERRIDES
    //////////////////////////////////////////////////////////////*/

    /// @inheritdoc Strategy
    function _totalAllocated() internal view override returns (uint256 _assets) {
        address _asset = address(asset());
        IComet _comet = comet();

        _assets = _comet.collateralBalanceOf(address(this), _asset);

        uint256 _debt = _comet.borrowBalanceOf(address(this));

        if (_debt > 0) {
            uint256 _debtInAssets = _quoteFromMarket(address(borrowToken()), _asset, _debt);
            if (_debtInAssets >= _assets) {
                return 0;
            }

            _assets -= _debtInAssets;
        }
    }

    /// @inheritdoc Strategy
    function _canTransferOut(IERC20 /*tokenOut_*/) internal pure override returns (bool) {
        return true;
    }

    /// @inheritdoc Strategy
    function _depositAsset(uint256 amount_) internal override {
        compoundV3.delegateDeposit(comet(), asset(), amount_);
    }

    /// @inheritdoc Strategy
    function _withdrawAsset(uint256 amount_) internal virtual override returns (uint256 _withdrawn) {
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

    /// @inheritdoc IBorrowStrategy
    function previewBorrowParams(
        bytes memory positionParams_
    ) external view returns (uint256 _collateralFactor, uint256 _interestRate, uint256 _minBorrowAmount) {
        (bytes memory _genericParams, bytes memory _customParams) = abi.decode(positionParams_, (bytes, bytes));
        IERC20 _asset = abi.decode(_genericParams, (IERC20));
        (IComet _comet, ) = abi.decode(_customParams, (IComet, IERC20));

        _collateralFactor = compoundV3.collateralFactorOf(_comet, _asset);
        _interestRate = compoundV3.interestRateOf(_comet);
        _minBorrowAmount = _comet.baseBorrowMin();
    }

    /// @inheritdoc IBorrowStrategy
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
    }

    /// @inheritdoc Strategy
    function _pull(bytes memory params_) internal override {
        (uint256 _repayAmount, uint256 _withdrawAmount) = abi.decode(params_, (uint256, uint256));

        IComet _comet = comet();

        compoundV3.delegateRepay(_comet, borrowToken(), _repayAmount);
        compoundV3.delegateWithdraw(_comet, asset(), _withdrawAmount);
    }

    /// @inheritdoc IBorrowStrategy
    function depositAndBorrow(uint256 depositAmount_, uint256 borrowAmount_) external isFeature {
        IComet _comet = comet();
        compoundV3.delegateDeposit(_comet, asset(), depositAmount_);
        compoundV3.delegateBorrow(_comet, borrowToken(), borrowAmount_);
    }

    /// @inheritdoc IBorrowStrategy
    function repayAndWithdraw(uint256 repayAmount_, uint256 withdrawAmount_) external isFeature {
        IComet _comet = comet();
        compoundV3.delegateRepay(_comet, borrowToken(), repayAmount_);
        compoundV3.delegateWithdraw(_comet, asset(), withdrawAmount_);
    }

    /// @inheritdoc IBorrowStrategy
    function deposit(uint256 amount_) external isFeature {
        compoundV3.delegateDeposit(comet(), asset(), amount_);
    }

    /// @inheritdoc IBorrowStrategy
    function borrow(uint256 amount_) external isFeature {
        compoundV3.delegateBorrow(comet(), borrowToken(), amount_);
    }

    /// @inheritdoc IBorrowStrategy
    function repay(uint256 amount_) external isFeature {
        compoundV3.delegateRepay(comet(), borrowToken(), amount_);
    }

    /// @inheritdoc IBorrowStrategy
    function withdraw(uint256 amount_) external isFeature {
        _withdrawAsset(amount_);
    }

    /*//////////////////////////////////////////////////////////////
                                GETTERS
    //////////////////////////////////////////////////////////////*/

    function claimableRewards() external returns (address _rewardToken, uint256 _claimableRewards) {
        (_rewardToken, _claimableRewards) = compoundV3.claimableRewards(comet(), address(this));
    }

    /// @inheritdoc IBorrowStrategy
    function borrowToken() public view returns (IERC20) {
        CompoundV3BorrowStrategyStorage storage $ = _getCompoundV3BorrowStrategyStorage();
        return $._borrowToken;
    }

    function comet() public view returns (IComet) {
        CompoundV3BorrowStrategyStorage storage $ = _getCompoundV3BorrowStrategyStorage();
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

    receive() external payable {}
}

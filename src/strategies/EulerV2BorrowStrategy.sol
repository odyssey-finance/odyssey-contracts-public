// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {IEVault} from "../interfaces/external/euler/evk/IEVault.sol";
import {IBorrowStrategy} from "src/interfaces/IBorrowStrategy.sol";
import {BorrowStrategy} from "./BorrowStrategy.sol";
import {Strategy} from "./Strategy.sol";
import {IMasterOracle} from "src/interfaces/external/IMasterOracle.sol";
import {EulerV2, EulerV2DelegateCalls} from "src/components/EulerV2.sol";

contract EulerV2BorrowStrategy is BorrowStrategy {
    using SafeERC20 for IERC20;
    using EulerV2DelegateCalls for EulerV2;

    string public constant override NAME = "EulerV2BorrowStrategy";
    EulerV2 public immutable eulerV2;

    error InvalidEulerVaultToken();
    error CouldNotBorrow();
    error CouldNotRepay();

    /*//////////////////////////////////////////////////////////////
                                STORAGE
    //////////////////////////////////////////////////////////////*/

    /// @custom:storage-location erc7201:odyssey.storage.EulerV2BorrowStrategy
    struct EulerV2BorrowStrategyStorage {
        IEVault _eVaultDeposit;
        IEVault _eVaultBorrow;
    }

    bytes32 private constant EulerV2BorrowStrategyStorageLocation =
        keccak256(abi.encode(uint256(keccak256("odyssey.storage.EulerV2BorrowStrategy")) - 1)) &
            ~bytes32(uint256(0xff));

    function _getEulerV2BorrowStrategyStorage() private pure returns (EulerV2BorrowStrategyStorage storage $) {
        bytes32 location = EulerV2BorrowStrategyStorageLocation;
        assembly {
            $.slot := location
        }
    }

    /*//////////////////////////////////////////////////////////////
                              CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    constructor(EulerV2 eulerV2_) {
        if (address(eulerV2_) == address(0)) revert AddressIsNull();

        eulerV2 = eulerV2_;
    }

    function _quoteFromLending(address tokenIn_, address tokenOut_, uint256 amountIn_) private view returns (uint256) {
        return eulerV2.quote(eVaultDeposit(), tokenIn_, tokenOut_, amountIn_);
    }

    function _quoteFromMarket(address tokenIn_, address tokenOut_, uint256 amountIn_) private view returns (uint256) {
        IMasterOracle _oracle = _masterOracle();
        if (address(_oracle) != address(0)) {
            return _oracle.quoteUsdToToken(tokenOut_, eulerV2.quoteTokenToUsd(eVaultDeposit(), tokenIn_, amountIn_));
        }
        return _quoteFromLending(tokenIn_, tokenOut_, amountIn_);
    }

    /*//////////////////////////////////////////////////////////////
                                 PARAMS
    //////////////////////////////////////////////////////////////*/

    /// @inheritdoc Strategy
    function _setCustomParams(bytes memory customParams_) internal override {
        (IEVault _eVaultDeposit, IEVault _eVaultBorrow) = abi.decode(customParams_, (IEVault, IEVault));

        if (address(_eVaultDeposit) == address(0)) revert AddressIsNull();
        if (address(_eVaultBorrow) == address(0)) revert AddressIsNull();
        if (_eVaultDeposit.asset() != address(asset())) revert InvalidEulerVaultToken();

        eulerV2.delegateEnableCollateral(_eVaultDeposit, _eVaultBorrow);

        EulerV2BorrowStrategyStorage storage $ = _getEulerV2BorrowStrategyStorage();
        $._eVaultDeposit = _eVaultDeposit;
        $._eVaultBorrow = _eVaultBorrow;
    }

    /*//////////////////////////////////////////////////////////////
                              OVERRIDES
    //////////////////////////////////////////////////////////////*/

    /// @inheritdoc Strategy
    function _canTransferOut(IERC20 tokenOut_) internal view override returns (bool) {
        return tokenOut_ != IERC20(address(eVaultDeposit()));
    }

    /// @inheritdoc Strategy
    function _totalAllocated() internal view override returns (uint256 _assets) {
        _assets = depositedAmount();

        uint256 _debt = borrowedAmount();

        if (_debt > 0) {
            uint256 _debtInAssets = _quoteFromMarket(address(borrowToken()), address(asset()), _debt);
            if (_debtInAssets >= _assets) {
                return 0;
            }

            _assets -= _debtInAssets;
        }
    }

    /// @inheritdoc Strategy
    function _depositAsset(uint256 assets_) internal override {
        eulerV2.delegateDeposit(eVaultDeposit(), assets_);
    }

    /// @inheritdoc Strategy
    function _withdrawAsset(uint256 assets_) internal virtual override returns (uint256 _withdrawn) {
        return eulerV2.delegateWithdraw(eVaultDeposit(), assets_);
    }

    /// @inheritdoc Strategy
    function _claimAll(
        bytes memory claimParams_
    ) internal override returns (IERC20[] memory _claimedTokens, uint256[] memory _claimedAmounts) {
        return eulerV2.delegateClaimAllRewards(claimParams_);
    }

    /// @inheritdoc IBorrowStrategy
    // _minBorrowAmount is zero
    function previewBorrowParams(
        bytes memory positionParams_
    ) external view returns (uint256 _collateralFactor, uint256 _interestRate, uint256 _minBorrowAmount) {
        (, bytes memory _customParams) = abi.decode(positionParams_, (bytes, bytes));
        (IEVault _eVaultDeposit, IEVault _eVaultBorrow) = abi.decode(_customParams, (IEVault, IEVault));

        _collateralFactor = eulerV2.collateralFactorOf(_eVaultBorrow, _eVaultDeposit);
        _interestRate = eulerV2.interestRateOf(_eVaultBorrow);
    }

    /// @inheritdoc IBorrowStrategy
    function ltv() external view override returns (uint256 _ltv) {
        if (!isOpen()) return 0;

        uint256 _debt = borrowedAmount();
        if (_debt == 0) return 0;

        uint256 _debtInAssets = _quoteFromLending(address(borrowToken()), address(asset()), _debt);
        return (_debtInAssets * 1e18) / depositedAmount();
    }

    /// @inheritdoc IBorrowStrategy
    function collateralFactor() public view override returns (uint256) {
        return eulerV2.collateralFactorOf(eVaultBorrow(), eVaultDeposit());
    }

    /// @inheritdoc IBorrowStrategy
    function interestRate() external view override returns (uint256) {
        return eulerV2.interestRateOf(eVaultBorrow());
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

        eulerV2.delegateDeposit(eVaultDeposit(), _amountIn);
        eulerV2.delegateBorrow(eVaultBorrow(), _borrowAmount);
    }

    /// @inheritdoc Strategy
    function _pull(bytes memory params_) internal override {
        (uint256 _repayAmount, uint256 _withdrawAmount) = abi.decode(params_, (uint256, uint256));

        eulerV2.delegateRepay(eVaultBorrow(), _repayAmount);
        eulerV2.delegateWithdraw(eVaultDeposit(), _withdrawAmount);
    }

    /// @inheritdoc IBorrowStrategy
    function depositAndBorrow(uint256 depositAmount_, uint256 borrowAmount_) external isFeature {
        eulerV2.delegateDeposit(eVaultDeposit(), depositAmount_);
        eulerV2.delegateBorrow(eVaultBorrow(), borrowAmount_);
    }

    /// @inheritdoc IBorrowStrategy
    function repayAndWithdraw(uint256 repayAmount_, uint256 withdrawAmount_) external isFeature {
        eulerV2.delegateRepay(eVaultBorrow(), repayAmount_);
        eulerV2.delegateWithdraw(eVaultDeposit(), withdrawAmount_);
    }

    /// @inheritdoc IBorrowStrategy
    function deposit(uint256 amount_) external isFeature {
        _depositAsset(amount_);
    }

    /// @inheritdoc IBorrowStrategy
    function borrow(uint256 amount_) external isFeature {
        eulerV2.delegateBorrow(eVaultBorrow(), amount_);
    }

    /// @inheritdoc IBorrowStrategy
    function repay(uint256 amount_) external isFeature {
        eulerV2.delegateRepay(eVaultBorrow(), amount_);
    }

    /// @inheritdoc IBorrowStrategy
    function withdraw(uint256 amount_) external isFeature {
        _withdrawAsset(amount_);
    }

    /*//////////////////////////////////////////////////////////////
                                GETTERS
    //////////////////////////////////////////////////////////////*/

    function eVaultDeposit() public view returns (IEVault) {
        EulerV2BorrowStrategyStorage storage $ = _getEulerV2BorrowStrategyStorage();
        return $._eVaultDeposit;
    }

    function eVaultBorrow() public view returns (IEVault) {
        EulerV2BorrowStrategyStorage storage $ = _getEulerV2BorrowStrategyStorage();
        return $._eVaultBorrow;
    }

    /// @inheritdoc IBorrowStrategy
    function borrowToken() public view returns (IERC20) {
        return IERC20(eVaultBorrow().asset());
    }

    /// @inheritdoc IBorrowStrategy
    function depositedAmount() public view returns (uint256) {
        if (!isOpen()) return 0;
        IEVault _eVault = eVaultDeposit();
        return _eVault.convertToAssets(_eVault.balanceOf(address(this)));
    }

    /// @inheritdoc IBorrowStrategy
    function borrowedAmount() public view returns (uint256) {
        if (!isOpen()) return 0;
        return eVaultBorrow().debtOf(address(this));
    }

    receive() external payable {}
}

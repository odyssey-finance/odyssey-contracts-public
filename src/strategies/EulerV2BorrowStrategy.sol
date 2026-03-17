// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {IEVault} from "../interfaces/external/euler/evk/IEVault.sol";
import {IBorrowStrategy} from "src/interfaces/IBorrowStrategy.sol";
import {Strategy, SwapParams} from "./Strategy.sol";
import {EulerV2, EulerV2DelegateCalls} from "src/components/EulerV2.sol";

contract EulerV2BorrowStrategy is IBorrowStrategy, Strategy {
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

    function _quote(address tokenIn_, address tokenOut_, uint256 amountIn_) private view returns (uint256 _amountOut) {
        return eulerV2.quote(eVaultDeposit(), address(tokenIn_), address(tokenOut_), amountIn_);
    }

    /*//////////////////////////////////////////////////////////////
                                 PARAMS
    //////////////////////////////////////////////////////////////*/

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
            uint256 _debtInAssets = _quote(address(borrowToken()), address(asset()), _debt);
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
    function _claimAllAndAllocate(
        SwapParams[] memory swapParams_,
        bytes memory claimParams_
    ) internal override returns (uint256 _claimedInAssets) {
        // 1. Claim
        (IERC20[] memory _rewardTokens, uint256[] memory _claimedAmounts) = eulerV2.delegateClaimAllRewards(
            claimParams_
        );

        // 2. Swap for `assets`
        _claimedInAssets = _swapRewardsForAssets(swapParams_, _rewardTokens, _claimedAmounts);

        // 3. Allocate
        if (_claimedInAssets > 0) {
            eulerV2.delegateDeposit(eVaultDeposit(), _claimedInAssets);
        }
    }

    /// @inheritdoc IBorrowStrategy
    function previewBorrowParams(
        bytes memory positionParams_
    ) external view returns (uint256 _collateralFactor, uint256 _interestRate) {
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

        uint256 _debtInAssets = _quote(address(borrowToken()), address(asset()), _debt);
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
        uint256 _debtInAssets = _quote(address(borrowToken()), address(asset()), _debt);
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
    function depositAndBorrow(bytes memory params_) external isFeature {
        (uint256 _depositAmount, uint256 _borrowAmount) = abi.decode(params_, (uint256, uint256));

        eulerV2.delegateDeposit(eVaultDeposit(), _depositAmount);
        eulerV2.delegateBorrow(eVaultBorrow(), _borrowAmount);
    }

    /// @inheritdoc IBorrowStrategy
    function repayAndWithdraw(bytes memory params_) external isFeature {
        (uint256 _repayAmount, uint256 _withdrawAmount) = abi.decode(params_, (uint256, uint256));

        eulerV2.delegateRepay(eVaultBorrow(), _repayAmount);
        eulerV2.delegateWithdraw(eVaultDeposit(), _withdrawAmount);
    }

    /// @inheritdoc IBorrowStrategy
    function deposit(bytes memory params_) external isFeature {
        _depositAsset({assets_: abi.decode(params_, (uint256))});
    }

    /// @inheritdoc IBorrowStrategy
    function borrow(bytes memory params_) external isFeature {
        eulerV2.delegateBorrow({eVault_: eVaultBorrow(), amount_: abi.decode(params_, (uint256))});
    }

    /// @inheritdoc IBorrowStrategy
    function repay(bytes memory params_) external isFeature {
        eulerV2.delegateRepay({eVault_: eVaultBorrow(), amount_: abi.decode(params_, (uint256))});
    }

    /// @inheritdoc IBorrowStrategy
    function withdraw(bytes memory params_) external isFeature {
        _withdrawAsset({assets_: abi.decode(params_, (uint256))});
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

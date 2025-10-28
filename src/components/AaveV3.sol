// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {IERC20, IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {Helpers} from "src/libraries/Helpers.sol";
import {IAToken, IVariableDebtToken, IPool, IPoolDataProvider, IIncentivesController, IPoolAddressesProvider, IAaveOracle} from "src/interfaces/external/IAaveV3.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";

/// @title Component delegate calls wrapper
library AaveV3DelegateCalls {
    using Address for address;

    function delegateSupply(AaveV3 aaveV3_, IAToken aToken_, uint256 amount_) internal {
        address(aaveV3_).functionDelegateCall((abi.encodeCall(AaveV3.supply, (aToken_, amount_))));
    }

    function delegateBorrow(AaveV3 aaveV3_, IVariableDebtToken vdToken_, uint256 amount_) internal {
        address(aaveV3_).functionDelegateCall((abi.encodeCall(AaveV3.borrow, (vdToken_, amount_))));
    }

    function delegateSetEMode(
        AaveV3 aaveV3_,
        uint8 eModeCategoryId_,
        address depositToken_,
        address borrowToken_
    ) internal {
        address(aaveV3_).functionDelegateCall(
            abi.encodeCall(AaveV3.setEMode, (eModeCategoryId_, depositToken_, borrowToken_))
        );
    }

    function delegateRepay(AaveV3 aaveV3_, IVariableDebtToken vdToken_, uint256 amount_) internal {
        address(aaveV3_).functionDelegateCall(abi.encodeCall(AaveV3.repay, (vdToken_, amount_)));
    }

    function delegateWithdraw(AaveV3 aaveV3_, IAToken aToken_, uint256 amount_) internal returns (uint256 _withdrawn) {
        bytes memory _ret = address(aaveV3_).functionDelegateCall(abi.encodeCall(AaveV3.withdraw, (aToken_, amount_)));
        return abi.decode(_ret, (uint256));
    }

    function delegateClaimRewards(
        AaveV3 aaveV3_,
        address[] memory tokens_
    ) internal returns (IERC20[] memory _claimedTokens, uint256[] memory _claimedAmounts) {
        bytes memory _ret = address(aaveV3_).functionDelegateCall(abi.encodeCall(AaveV3.claimRewards, (tokens_)));
        return abi.decode(_ret, (IERC20[], uint256[]));
    }
}

/// @title Aave V3 component
/// @dev This contract is meant to be called only by the strategies as a way to extend their capabilities
contract AaveV3 {
    using SafeERC20 for IERC20;

    IPoolAddressesProvider public immutable POOL_ADDRESSES_PROVIDER;

    error AddressIsNull();
    error PriceError();
    error ThereIsNoRewardsToClaim();
    error InvalidEModeCategory();
    error HealthFactorTooLow();

    constructor(IPoolAddressesProvider poolAddressesProvider_) {
        if (address(poolAddressesProvider_) == address(0)) revert AddressIsNull();

        POOL_ADDRESSES_PROVIDER = poolAddressesProvider_;
    }

    /// @notice Get reserve tokens
    /// @param depositToken_ The deposit token
    /// @param borrowToken_ The borrow token
    function getReserveTokens(
        IERC20 depositToken_,
        IERC20 borrowToken_
    ) external view returns (address _aTokenDeposit, address _aTokenBorrow, address _vdTokenBorrow) {
        IPoolDataProvider _dataProvider = IPoolDataProvider(POOL_ADDRESSES_PROVIDER.getPoolDataProvider());
        (_aTokenDeposit, , ) = _dataProvider.getReserveTokensAddresses(address(depositToken_));
        (_aTokenBorrow, , _vdTokenBorrow) = _dataProvider.getReserveTokensAddresses(address(borrowToken_));
    }

    function setEMode(uint8 eModeCategoryId_, address depositToken_, address borrowToken_) external {
        IPool _pool = POOL_ADDRESSES_PROVIDER.getPool();
        if (eModeCategoryId_ != 0) {
            if (!_isEModeCategoryIdValid(eModeCategoryId_, _pool, depositToken_, true)) revert InvalidEModeCategory();
            if (!_isEModeCategoryIdValid(eModeCategoryId_, _pool, borrowToken_, false)) revert InvalidEModeCategory();
        }
        _pool.setUserEMode(eModeCategoryId_);
        (, , , , , uint256 _healthFactor) = _pool.getUserAccountData(address(this));
        if (_healthFactor <= 1e18) revert HealthFactorTooLow();
    }

    /// @notice Supply/Deposit
    /// @param aToken_ The aToken
    /// @param amount_ The deposit amount  (Use `MAX_UINT256` to deposit all balance)
    function supply(IAToken aToken_, uint256 amount_) external {
        IERC20 _asset = getUnderlying(aToken_);
        amount_ = Helpers.amountOrAllBalanceIfMax(_asset, amount_);

        if (amount_ == 0) return;

        IPool _pool = POOL_ADDRESSES_PROVIDER.getPool();

        _asset.forceApprove(address(_pool), 0);
        _asset.forceApprove(address(_pool), amount_);
        _pool.supply({asset: address(_asset), amount: amount_, onBehalfOf: address(this), referralCode: 0});
    }

    /// @notice Borrow
    /// @param vdToken_ The vdToken
    /// @param amount_ The amount to borrow
    function borrow(IVariableDebtToken vdToken_, uint256 amount_) external {
        if (amount_ == 0) return;

        address _asset = vdToken_.UNDERLYING_ASSET_ADDRESS();

        POOL_ADDRESSES_PROVIDER.getPool().borrow({
            asset: _asset,
            amount: amount_,
            interestRateMode: 2, // variable rate borrow
            referralCode: 0,
            onBehalfOf: address(this)
        });
    }

    /// @notice Repay
    /// @param vdToken_ The vsToken
    /// @param amount_ The amount to repay (Use `MAX_UINT256` to repay all debt or all balance - which is lower)
    function repay(IVariableDebtToken vdToken_, uint256 amount_) external {
        IERC20 _asset = getUnderlying(vdToken_);

        if (amount_ == type(uint256).max) {
            amount_ = vdToken_.balanceOf(address(this));
        }

        if (amount_ == 0) return;

        IPool _pool = POOL_ADDRESSES_PROVIDER.getPool();

        _asset.forceApprove(address(_pool), 0);
        _asset.forceApprove(address(_pool), amount_);
        _pool.repay({
            asset: address(_asset),
            amount: amount_,
            interestRateMode: 2, // variable rate borrow
            onBehalfOf: address(this)
        });
    }

    /// @notice Withdraw
    /// @param aToken_ The aToken
    /// @param amount_ The amount to withdraw (Use `MAX_UINT256` to withdraw all)
    /// @return _withdrawn The withdrawn amount
    function withdraw(IAToken aToken_, uint256 amount_) external returns (uint256 _withdrawn) {
        IERC20 _asset = getUnderlying(aToken_);

        if (amount_ == type(uint256).max) {
            amount_ = aToken_.balanceOf(address(this));
        }

        if (amount_ == 0) return 0;

        POOL_ADDRESSES_PROVIDER.getPool().withdraw(address(_asset), amount_, address(this));

        return amount_;
    }

    /// @notice Get the aToken's underlying
    function getUnderlying(IERC20 aToken_) private view returns (IERC20) {
        return IERC20(IAToken(address(aToken_)).UNDERLYING_ASSET_ADDRESS());
    }

    /// @notice Get pending rewards
    function claimableRewards(
        address[] memory tokens_,
        address user
    ) external view returns (IERC20[] memory _rewardTokens, uint256[] memory _unclaimedAmounts) {
        (_rewardTokens, _unclaimedAmounts) = _getIncentivesController(tokens_).getAllUserRewards(tokens_, user);
    }

    /// @notice Claim all rewards
    /// @param tokens_ aToken/vToken/sToken entitle to receive rewards
    /// @return _rewardTokens Claimed tokens
    /// @return _claimedAmounts Claimed amounts
    function claimRewards(
        address[] memory tokens_
    ) external returns (IERC20[] memory _rewardTokens, uint256[] memory _claimedAmounts) {
        (_rewardTokens, _claimedAmounts) = _getIncentivesController(tokens_).claimAllRewards(tokens_, address(this));
    }

    function _getIncentivesController(address[] memory tokens_) private view returns (IIncentivesController) {
        try IAToken(tokens_[0]).getIncentivesController() returns (IIncentivesController _ic) {
            return _ic;
        } catch {
            try IAToken(tokens_[1]).getIncentivesController() returns (IIncentivesController _ic) {
                return _ic;
            } catch {
                revert ThereIsNoRewardsToClaim();
            }
        }
    }

    function interestRateOf(IVariableDebtToken aToken_) external view returns (uint256) {
        IERC20 _asset = getUnderlying(aToken_);
        IPool.ReserveDataLegacy memory _data = POOL_ADDRESSES_PROVIDER.getPool().getReserveData(address(_asset));
        // Note: AaveV3 uses `ray` unit for borrow rates
        return _data.currentVariableBorrowRate / 1e9;
    }

    function collateralFactorOf(IAToken aToken_, uint8 eModeCategoryId_) external view returns (uint256) {
        uint256 _ltvBps;
        address _asset = address(getUnderlying(aToken_));
        if (eModeCategoryId_ == 0) {
            IPoolDataProvider _dataProvider = IPoolDataProvider(POOL_ADDRESSES_PROVIDER.getPoolDataProvider());
            (, _ltvBps, , , , , , , , ) = _dataProvider.getReserveConfigurationData(_asset);
        } else {
            IPool _pool = POOL_ADDRESSES_PROVIDER.getPool();
            if (!_isEModeCategoryIdValid(eModeCategoryId_, _pool, _asset, true)) revert InvalidEModeCategory();
            _ltvBps = (_pool.getEModeCategoryCollateralConfig(eModeCategoryId_)).ltv;
        }
        // Note: AaveV3 uses `BPS` unit for CF
        return _ltvBps * 1e14;
    }

    function getUserEMode(address user_) external view returns (uint256 _eModeCategoryId) {
        return POOL_ADDRESSES_PROVIDER.getPool().getUserEMode(user_);
    }

    function healthFactorOf(address user_) external view returns (uint256 _healthFactor) {
        (, , , , , _healthFactor) = POOL_ADDRESSES_PROVIDER.getPool().getUserAccountData(user_);
    }

    function quote(address tokenIn_, address tokenOut_, uint256 amountIn_) public view returns (uint256 _amountOut) {
        IAaveOracle _oracle = POOL_ADDRESSES_PROVIDER.getPriceOracle();
        uint256 _tokenInPrice = _oracle.getAssetPrice(tokenIn_);
        uint256 _tokenOutPrice = _oracle.getAssetPrice(tokenOut_);

        if (_tokenInPrice == 0 || _tokenOutPrice == 0) revert PriceError();

        _amountOut = ((_tokenInPrice * amountIn_ * (10 ** IERC20Metadata(tokenOut_).decimals())) /
            (10 ** IERC20Metadata(tokenIn_).decimals() * _tokenOutPrice));
    }

    /// @dev Quote token to USD (using 18 decimals)
    function quoteTokenToUsd(address token_, uint256 amount_) external view returns (uint256 _amountOut) {
        // Note: The Aave oracle uses 8 decimals
        return
            (amount_ * POOL_ADDRESSES_PROVIDER.getPriceOracle().getAssetPrice(token_) * 1e10) /
            (10 ** IERC20Metadata(token_).decimals());
    }

    function _isEModeCategoryIdValid(
        uint8 eModeCategoryId_,
        IPool pool_,
        address token_,
        bool isCollateral_
    ) internal view returns (bool) {
        uint16 _reserveId = pool_.getReserveData(token_).id;
        if (_reserveId >= 128) return false;
        uint128 _bitmap;
        if (isCollateral_) {
            _bitmap = pool_.getEModeCategoryCollateralBitmap(eModeCategoryId_);
        } else {
            _bitmap = pool_.getEModeCategoryBorrowableBitmap(eModeCategoryId_);
        }
        return (_bitmap >> _reserveId) & 1 != 0;
    }
}

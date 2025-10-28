// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {IERC20, IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {ILToken, ICore, IRateModel, IPriceCalculator} from "../interfaces/external/ILayerBank.sol";
import {IWETH} from "src/interfaces/external/IWETH.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {Helpers} from "src/libraries/Helpers.sol";

/// @title Component delegate calls wrapper
library LayerBankDelegateCalls {
    using Address for address;

    function delegateEnterMarkets(LayerBank layerBank_, ILToken _lTokenDeposit, ILToken _lTokenBorrow) internal {
        address(layerBank_).functionDelegateCall(
            abi.encodeCall(LayerBank.enterMarkets, (_lTokenDeposit, _lTokenBorrow))
        );
    }

    function delegateDeposit(LayerBank layerBank_, ILToken lToken_, uint256 amount_) internal {
        address(layerBank_).functionDelegateCall(abi.encodeCall(LayerBank.deposit, (lToken_, amount_)));
    }

    function delegateBorrow(LayerBank layerBank_, ILToken lToken_, uint256 amount_) internal {
        address(layerBank_).functionDelegateCall(abi.encodeCall(LayerBank.borrow, (lToken_, amount_)));
    }

    function delegateRepay(LayerBank layerBank_, ILToken lToken_, uint256 amount_) internal {
        address(layerBank_).functionDelegateCall(abi.encodeCall(LayerBank.repay, (lToken_, amount_)));
    }

    function delegateWithdraw(
        LayerBank layerBank_,
        ILToken lToken_,
        uint256 amount_
    ) internal returns (uint256 _withdrawn) {
        bytes memory _ret = address(layerBank_).functionDelegateCall(
            abi.encodeCall(LayerBank.withdraw, (lToken_, amount_))
        );
        return abi.decode(_ret, (uint256));
    }

    function delegateClaimAllRewards(LayerBank layerBank_) internal returns (address _rewardToken, uint256 _claimed) {
        bytes memory _ret = address(layerBank_).functionDelegateCall(abi.encodeCall(LayerBank.claimAllRewards, ()));
        return abi.decode(_ret, (address, uint256));
    }
}

/// @title LayerBank component
/// @dev This contract is meant to be called only by the strategies as a way to extend their capabilities
contract LayerBank {
    using SafeERC20 for IERC20;

    IWETH public immutable WETH;
    ICore public immutable CORE;
    address public immutable LAB;

    error AddressIsNull();
    error PriceError();

    constructor(IWETH weth_, ICore core_) {
        if (address(weth_) == address(0)) revert AddressIsNull();
        if (address(core_) == address(0)) revert AddressIsNull();
        WETH = weth_;
        CORE = core_;
        LAB = CORE.labDistributor().LAB();
    }

    /// @notice Enter Markets
    /// @param lTokenDeposit_ The LToken to deposit to
    /// @param lTokenBorrow_ The LToken to borrow from
    function enterMarkets(ILToken lTokenDeposit_, ILToken lTokenBorrow_) external {
        address[] memory _lTokens = new address[](2);
        _lTokens[0] = address(lTokenDeposit_);
        _lTokens[1] = address(lTokenBorrow_);

        CORE.enterMarkets(_lTokens);
    }

    /// @notice Deposit
    /// @param lToken_ The LToken
    /// @param amount_ The deposit amount  (Use `MAX_UINT256` to deposit all balance)
    function deposit(ILToken lToken_, uint256 amount_) external {
        IERC20 _underlying = getUnderlying(lToken_);

        amount_ = Helpers.amountOrAllBalanceIfMax(_underlying, amount_);

        if (amount_ == 0) return;

        if (isLEther(lToken_)) {
            WETH.withdraw(amount_);
            CORE.supply{value: amount_}(address(lToken_), amount_);
        } else {
            _underlying.forceApprove(address(lToken_), 0);
            _underlying.forceApprove(address(lToken_), amount_);
            CORE.supply(address(lToken_), amount_);
        }
    }

    /// @notice Borrow
    /// @param lToken_ The LToken
    /// @param amount_ The amount to borrow
    function borrow(ILToken lToken_, uint256 amount_) external {
        if (amount_ == 0) return;

        CORE.borrow(address(lToken_), amount_);
        if (isLEther(lToken_)) {
            WETH.deposit{value: amount_}();
        }
    }

    /// @notice Repay
    /// @param lToken_ The LToken
    /// @param amount_ The amount to repay (Use `MAX_UINT256` to repay all debt or all balance - which is lower)
    function repay(ILToken lToken_, uint256 amount_) external {
        if (amount_ == type(uint256).max) {
            amount_ = lToken_.accruedBorrowBalanceOf(address(this));
        }

        if (amount_ == 0) return;

        if (isLEther(lToken_)) {
            WETH.withdraw(amount_);
            CORE.repayBorrow{value: amount_}(address(lToken_), amount_);
        } else {
            IERC20 _underlying = getUnderlying(lToken_);
            _underlying.forceApprove(address(lToken_), 0);
            _underlying.forceApprove(address(lToken_), amount_);
            CORE.repayBorrow(address(lToken_), amount_);
        }
    }

    /// @notice Withdraw
    /// @param lToken_ The LToken
    /// @param amount_ The amount to withdraw (Use `MAX_UINT256` to withdraw all)
    /// @return _withdrawn The withdrawn amount
    function withdraw(ILToken lToken_, uint256 amount_) external returns (uint256 _withdrawn) {
        if (amount_ == type(uint256).max) {
            amount_ = lToken_.underlyingBalanceOf(address(this));
        }

        if (amount_ == 0) return 0;

        CORE.redeemUnderlying(address(lToken_), amount_);

        if (isLEther(lToken_)) {
            WETH.deposit{value: amount_}();
        }

        return amount_;
    }

    /// @notice Get claimable rewards
    function claimableRewards() external view returns (uint256 _claimableRewards) {
        return CORE.labDistributor().accuredLAB(CORE.marketListOf(address(this)), address(this));
    }

    /// @notice Claim rewards
    function claimAllRewards() external returns (address _rewardToken, uint256 _claimedRewards) {
        CORE.claimLab();
        _rewardToken = LAB;
        _claimedRewards = IERC20(_rewardToken).balanceOf(address(this));
    }

    /// @notice Check if the LToken is LEther
    function isLEther(ILToken lToken_) private view returns (bool) {
        // if underlying is address(0) then it is LEther
        return lToken_.underlying() == address(0);
    }

    /// @notice Get the LToken's underlying
    function getUnderlying(ILToken lToken_) public view returns (IERC20) {
        if (isLEther(lToken_)) return WETH;
        else return IERC20(lToken_.underlying());
    }

    function getInterestRateOf(ILToken lToken_) external view returns (uint256) {
        IRateModel _rateModel = lToken_.getRateModel();
        uint256 borrowRate = _rateModel.getBorrowRate(
            lToken_.getCash(),
            lToken_._totalBorrow(),
            lToken_.totalReserve()
        );

        return borrowRate * 365.25 days;
    }

    function collateralFactorOf(ILToken lToken_) external view returns (uint256 _collateralFactor) {
        _collateralFactor = CORE.marketInfoOf(address(lToken_)).collateralFactor;
    }

    function quote(address tokenIn_, address tokenOut_, uint256 amountIn_) public view returns (uint256 _amountOut) {
        IPriceCalculator _priceCalculator = CORE.priceCalculator();

        uint256 _tokenInPrice = _priceCalculator.priceOf(tokenIn_ == address(WETH) ? address(0) : tokenIn_);
        uint256 _tokenOutPrice = _priceCalculator.priceOf(tokenOut_ == address(WETH) ? address(0) : tokenOut_);

        if (_tokenInPrice == 0 || _tokenOutPrice == 0) revert PriceError();

        return ((_tokenInPrice * amountIn_ * (10 ** IERC20Metadata(tokenOut_).decimals())) /
            (10 ** IERC20Metadata(tokenIn_).decimals() * _tokenOutPrice));
    }

    /// @dev Quote token to USD (using 18 decimals)
    function quoteTokenToUsd(address token_, uint256 amount_) public view returns (uint256 _amountOut) {
        IPriceCalculator _priceCalculator = CORE.priceCalculator();
        uint256 _price = _priceCalculator.priceOf(token_ == address(WETH) ? address(0) : token_);

        if (_price == 0) revert PriceError();

        // Note: LayerBank uses 18 decimals for USD
        return (amount_ * _price) / (10 ** (IERC20Metadata(token_).decimals()));
    }
}

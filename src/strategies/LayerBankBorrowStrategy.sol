// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {IBorrowStrategy} from "src/interfaces/IBorrowStrategy.sol";
import {ILToken} from "../interfaces/external/ILayerBank.sol";
import {Strategy, SwapParams} from "./Strategy.sol";
import {LayerBank, LayerBankDelegateCalls} from "src/components/LayerBank.sol";

contract LayerBankBorrowStrategy is IBorrowStrategy, Strategy {
    using SafeERC20 for IERC20;
    using LayerBankDelegateCalls for LayerBank;

    string public constant override NAME = "LayerBankBorrowStrategy";
    LayerBank public immutable layerBank;

    error InvalidLayerBankToken();
    error CouldNotBorrow();
    error CouldNotRepay();

    /*//////////////////////////////////////////////////////////////
                                STORAGE
    //////////////////////////////////////////////////////////////*/

    /// @custom:storage-location erc7201:odyssey.storage.LayerBankBorrowStrategy
    struct LayerBankBorrowStrategyStorage {
        ILToken _lTokenDeposit;
        ILToken _lTokenBorrow;
    }

    bytes32 private constant LayerBankBorrowStrategyStorageLocation =
        keccak256(abi.encode(uint256(keccak256("odyssey.storage.LayerBankBorrowStrategy")) - 1)) &
            ~bytes32(uint256(0xff));

    function _getLayerBankBorrowStrategyStorage() private pure returns (LayerBankBorrowStrategyStorage storage $) {
        bytes32 location = LayerBankBorrowStrategyStorageLocation;
        assembly {
            $.slot := location
        }
    }

    /*//////////////////////////////////////////////////////////////
                              CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    constructor(LayerBank layerBank_) {
        if (address(layerBank_) == address(0)) revert AddressIsNull();

        layerBank = layerBank_;
    }

    function _quote(address tokenIn_, address tokenOut_, uint256 amountIn_) private view returns (uint256 _amountOut) {
        return layerBank.quote(address(tokenIn_), address(tokenOut_), amountIn_);
    }

    /*//////////////////////////////////////////////////////////////
                                 PARAMS
    //////////////////////////////////////////////////////////////*/

    function _setCustomParams(bytes memory customParams_) internal override {
        (ILToken _lTokenDeposit, ILToken _lTokenBorrow) = abi.decode(customParams_, (ILToken, ILToken));

        if (address(_lTokenDeposit) == address(0)) revert AddressIsNull();
        if (address(_lTokenBorrow) == address(0)) revert AddressIsNull();
        if (layerBank.getUnderlying(_lTokenDeposit) != asset()) revert InvalidLayerBankToken();

        layerBank.delegateEnterMarkets(_lTokenDeposit, _lTokenBorrow);

        LayerBankBorrowStrategyStorage storage $ = _getLayerBankBorrowStrategyStorage();
        $._lTokenBorrow = _lTokenBorrow;
        $._lTokenDeposit = _lTokenDeposit;
    }

    /*//////////////////////////////////////////////////////////////
                              OVERRIDES
    //////////////////////////////////////////////////////////////*/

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
    function _depositAsset(uint256 amount_) internal override {
        layerBank.delegateDeposit(lTokenDeposit(), amount_);
    }

    /// @inheritdoc Strategy
    function _withdrawAsset(uint256 amount_) internal virtual override returns (uint256 _withdrawn) {
        return layerBank.delegateWithdraw(lTokenDeposit(), amount_);
    }

    /// @inheritdoc Strategy
    function _claimAllAndAllocate(
        SwapParams[] memory swapParams_,
        bytes memory /*extraParams_*/
    ) internal override returns (uint256 _claimedInAssets) {
        // 1. Claim
        (address _rewardToken, uint256 _claimed) = layerBank.delegateClaimAllRewards();

        if (_claimed == 0) return 0;

        // 2. Swap for `assets`
        _claimedInAssets = _swapRewardsForAssets(swapParams_, IERC20(_rewardToken), _claimed);

        // 3. Allocate
        if (_claimedInAssets > 0) {
            layerBank.delegateDeposit(lTokenDeposit(), _claimedInAssets);
        }
    }

    /// @inheritdoc Strategy
    function _canTransferOut(IERC20 tokenOut_) internal view override returns (bool) {
        return tokenOut_ != IERC20(address(lTokenDeposit()));
    }

    /// @inheritdoc IBorrowStrategy
    function previewBorrowParams(
        bytes memory positionParams_
    ) external view returns (uint256 _collateralFactor, uint256 _interestRate) {
        (, bytes memory _customParams) = abi.decode(positionParams_, (bytes, bytes));
        (ILToken _lTokenDeposit, ILToken _lTokenBorrow) = abi.decode(_customParams, (ILToken, ILToken));

        _collateralFactor = layerBank.collateralFactorOf(_lTokenDeposit);
        _interestRate = layerBank.getInterestRateOf(_lTokenBorrow);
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
        return layerBank.collateralFactorOf(lTokenDeposit());
    }

    /// @inheritdoc IBorrowStrategy
    function interestRate() external view override returns (uint256) {
        return layerBank.getInterestRateOf(lTokenBorrow());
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

        _depositAsset(_amountIn);
        layerBank.delegateBorrow(lTokenBorrow(), _borrowAmount);
    }

    /// @inheritdoc Strategy
    function _pull(bytes memory params_) internal override {
        (uint256 _repayAmount, uint256 _withdrawAmount) = abi.decode(params_, (uint256, uint256));

        layerBank.delegateRepay(lTokenBorrow(), _repayAmount);
        _withdrawAsset(_withdrawAmount);
    }

    /// @inheritdoc IBorrowStrategy
    function depositAndBorrow(bytes memory params_) external isFeature {
        (uint256 _depositAmount, uint256 _borrowAmount) = abi.decode(params_, (uint256, uint256));

        _depositAsset(_depositAmount);
        layerBank.delegateBorrow(lTokenBorrow(), _borrowAmount);
    }

    /// @inheritdoc IBorrowStrategy
    function repayAndWithdraw(bytes memory params_) external isFeature {
        (uint256 _repayAmount, uint256 _withdrawAmount) = abi.decode(params_, (uint256, uint256));

        layerBank.delegateRepay(lTokenBorrow(), _repayAmount);
        _withdrawAsset(_withdrawAmount);
    }

    /// @inheritdoc IBorrowStrategy
    function deposit(bytes memory params_) external isFeature {
        _depositAsset({amount_: abi.decode(params_, (uint256))});
    }

    /// @inheritdoc IBorrowStrategy
    function borrow(bytes memory params_) external isFeature {
        layerBank.delegateBorrow({lToken_: lTokenBorrow(), amount_: abi.decode(params_, (uint256))});
    }

    /// @inheritdoc IBorrowStrategy
    function repay(bytes memory params_) external isFeature {
        layerBank.delegateRepay({lToken_: lTokenBorrow(), amount_: abi.decode(params_, (uint256))});
    }

    /// @inheritdoc IBorrowStrategy
    function withdraw(bytes memory params_) external isFeature {
        _withdrawAsset({amount_: abi.decode(params_, (uint256))});
    }

    /*//////////////////////////////////////////////////////////////
                                GETTERS
    //////////////////////////////////////////////////////////////*/

    function lTokenDeposit() public view returns (ILToken) {
        LayerBankBorrowStrategyStorage storage $ = _getLayerBankBorrowStrategyStorage();
        return $._lTokenDeposit;
    }

    function lTokenBorrow() public view returns (ILToken) {
        LayerBankBorrowStrategyStorage storage $ = _getLayerBankBorrowStrategyStorage();
        return $._lTokenBorrow;
    }

    /// @inheritdoc IBorrowStrategy
    function borrowToken() public view returns (IERC20) {
        return layerBank.getUnderlying(lTokenBorrow());
    }

    /// @inheritdoc IBorrowStrategy
    function depositedAmount() public view returns (uint256) {
        if (!isOpen()) return 0;
        ILToken _lTokenDeposit = lTokenDeposit();
        return ((_lTokenDeposit.balanceOf(address(this)) * _lTokenDeposit.exchangeRate()) / 1e18);
    }

    /// @inheritdoc IBorrowStrategy
    function borrowedAmount() public view returns (uint256) {
        if (!isOpen()) return 0;
        return lTokenBorrow().borrowBalanceOf(address(this));
    }

    receive() external payable {}
}

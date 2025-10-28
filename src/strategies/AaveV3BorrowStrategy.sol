// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IAToken, IVariableDebtToken} from "src/interfaces/external/IAaveV3.sol";
import {IBorrowStrategy} from "src/interfaces/IBorrowStrategy.sol";
import {Strategy, SwapAggregator, SwapParams} from "./Strategy.sol";
import {AaveV3, AaveV3DelegateCalls} from "src/components/AaveV3.sol";

contract AaveV3BorrowStrategy is IBorrowStrategy, Strategy {
    using SafeERC20 for IERC20;
    using AaveV3DelegateCalls for AaveV3;

    AaveV3 public immutable aaveV3;

    /*//////////////////////////////////////////////////////////////
                                STORAGE
    //////////////////////////////////////////////////////////////*/

    /// @custom:storage-location erc7201:odyssey.storage.AaveV3BorrowStrategy
    struct AaveV3BorrowStrategyStorage {
        IAToken _aTokenDeposit;
        IERC20 _borrowToken;
        IVariableDebtToken _vdTokenBorrow;
    }

    bytes32 private constant AaveV3BorrowStrategyStorageLocation =
        keccak256(abi.encode(uint256(keccak256("odyssey.storage.AaveV3BorrowStrategy")) - 1)) & ~bytes32(uint256(0xff));

    function _getAaveV3BorrowStrategyStorage() private pure returns (AaveV3BorrowStrategyStorage storage $) {
        bytes32 location = AaveV3BorrowStrategyStorageLocation;
        assembly {
            $.slot := location
        }
    }

    /*//////////////////////////////////////////////////////////////
                              CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    constructor(SwapAggregator swapAggregator_, AaveV3 aaveV3_) Strategy(swapAggregator_) {
        if (address(aaveV3_) == address(0)) revert AddressIsNull();

        aaveV3 = aaveV3_;
    }

    function _quote(address tokenIn_, address tokenOut_, uint256 amountIn_) private view returns (uint256 _amountOut) {
        _amountOut = aaveV3.quote(tokenIn_, tokenOut_, amountIn_);
    }

    /*//////////////////////////////////////////////////////////////
                                 PARAMS
    //////////////////////////////////////////////////////////////*/

    /// @inheritdoc Strategy
    function _setCustomParams(bytes memory _customParams) internal override {
        (IERC20 _borrowToken, uint8 _eModeCategoryId) = abi.decode(_customParams, (IERC20, uint8));

        if (address(_borrowToken) == address(0)) revert AddressIsNull();

        (address _aTokenDeposit, , address _vdTokenBorrow) = aaveV3.getReserveTokens(asset(), _borrowToken);

        if (_aTokenDeposit == address(0)) revert AddressIsNull();
        if (_vdTokenBorrow == address(0)) revert AddressIsNull();

        if (_eModeCategoryId != 0) {
            aaveV3.delegateSetEMode(_eModeCategoryId, address(asset()), address(_borrowToken));
        }

        AaveV3BorrowStrategyStorage storage $ = _getAaveV3BorrowStrategyStorage();
        $._aTokenDeposit = IAToken(_aTokenDeposit);
        $._borrowToken = _borrowToken;
        $._vdTokenBorrow = IVariableDebtToken(_vdTokenBorrow);
    }

    /*//////////////////////////////////////////////////////////////
                               OVERRIDES
    //////////////////////////////////////////////////////////////*/

    /// @inheritdoc Strategy
    function _canTransferOut(IERC20 tokenOut_) internal view override returns (bool) {
        return tokenOut_ == borrowToken();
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
    function _depositAsset(uint256 amount_) internal override {
        aaveV3.delegateSupply(aTokenDeposit(), amount_);
    }

    /// @inheritdoc Strategy
    function _withdrawAsset(uint256 amount_) internal virtual override returns (uint256 _withdrawn) {
        return aaveV3.delegateWithdraw(aTokenDeposit(), amount_);
    }

    /// @inheritdoc Strategy
    function _claimAllAndAllocate(
        SwapParams[] memory swapParams_,
        bytes memory /*extraParams_*/
    ) internal override returns (uint256 _claimedInAssets) {
        // 1. Claim
        IAToken _aTokenDeposit = aTokenDeposit();

        address[] memory _tokens = new address[](2);
        _tokens[0] = address(_aTokenDeposit);
        _tokens[1] = address(vdTokenBorrow());

        (IERC20[] memory _rewardTokens, uint256[] memory _claimed) = aaveV3.delegateClaimRewards(_tokens);

        // 2. Swap for `assets`
        _claimedInAssets = _swapRewardsForAssets(swapParams_, _rewardTokens, _claimed);

        // 3. Allocate
        if (_claimedInAssets > 0) {
            aaveV3.delegateSupply(_aTokenDeposit, _claimedInAssets);
        }
    }

    /// @inheritdoc IBorrowStrategy
    function previewBorrowParams(
        bytes memory positionParams_
    ) external view returns (uint256 _collateralFactor, uint256 _interestRate) {
        (bytes memory _genericParams, bytes memory _customParams) = abi.decode(positionParams_, (bytes, bytes));
        IERC20 _asset = abi.decode(_genericParams, (IERC20));
        (IERC20 _borrowToken, uint8 _eModeCategoryId) = abi.decode(_customParams, (IERC20, uint8));
        (address _aTokenDeposit, , address _vdTokenBorrow) = aaveV3.getReserveTokens(_asset, _borrowToken);

        _collateralFactor = aaveV3.collateralFactorOf(IAToken(_aTokenDeposit), _eModeCategoryId);
        _interestRate = aaveV3.interestRateOf(IVariableDebtToken(_vdTokenBorrow));
    }

    /// @inheritdoc IBorrowStrategy
    function ltv() external view override returns (uint256 _ltv) {
        if (!isOpen()) return 0;

        uint256 _debt = vdTokenBorrow().balanceOf(address(this));

        if (_debt == 0) return 0;

        return
            (_quote(address(borrowToken()), address(asset()), _debt) * 1e18) / aTokenDeposit().balanceOf(address(this));
    }

    /// @inheritdoc IBorrowStrategy
    function collateralFactor() external view override returns (uint256) {
        uint256 _eModeCategoryId = aaveV3.getUserEMode(address(this));
        return aaveV3.collateralFactorOf(aTokenDeposit(), uint8(_eModeCategoryId));
    }

    /// @inheritdoc IBorrowStrategy
    function interestRate() external view override returns (uint256) {
        return aaveV3.interestRateOf(vdTokenBorrow());
    }

    /// @inheritdoc IBorrowStrategy
    function healthFactor() external view override returns (uint256) {
        return aaveV3.healthFactorOf(address(this));
    }

    /*//////////////////////////////////////////////////////////////
                                FEATURES
    //////////////////////////////////////////////////////////////*/

    /// @inheritdoc Strategy
    function _push(bytes memory params_) internal override {
        (uint256 _amountIn, uint256 _borrowAmount) = abi.decode(params_, (uint256, uint256));

        _depositAsset(_amountIn);
        aaveV3.delegateBorrow(vdTokenBorrow(), _borrowAmount);
    }

    /// @inheritdoc Strategy
    function _pull(bytes memory params_) internal override {
        (uint256 _repayAmount, uint256 _withdrawAmount) = abi.decode(params_, (uint256, uint256));

        aaveV3.delegateRepay(vdTokenBorrow(), _repayAmount);
        _withdrawAsset(_withdrawAmount);
    }

    /// @inheritdoc IBorrowStrategy
    function depositAndBorrow(bytes memory params_) external isFeature {
        (uint256 _depositAmount, uint256 _borrowAmount) = abi.decode(params_, (uint256, uint256));

        _depositAsset(_depositAmount);
        aaveV3.delegateBorrow(vdTokenBorrow(), _borrowAmount);
    }

    /// @inheritdoc IBorrowStrategy
    function repayAndWithdraw(bytes memory params_) external isFeature {
        (uint256 _repayAmount, uint256 _withdrawAmount) = abi.decode(params_, (uint256, uint256));

        aaveV3.delegateRepay(vdTokenBorrow(), _repayAmount);
        _withdrawAsset(_withdrawAmount);
    }

    /// @inheritdoc IBorrowStrategy
    function deposit(bytes memory params_) external isFeature {
        _depositAsset({amount_: abi.decode(params_, (uint256))});
    }

    /// @inheritdoc IBorrowStrategy
    function borrow(bytes memory params_) external isFeature {
        aaveV3.delegateBorrow({vdToken_: vdTokenBorrow(), amount_: abi.decode(params_, (uint256))});
    }

    /// @inheritdoc IBorrowStrategy
    function repay(bytes memory params_) external isFeature {
        aaveV3.delegateRepay({vdToken_: vdTokenBorrow(), amount_: abi.decode(params_, (uint256))});
    }

    /// @inheritdoc IBorrowStrategy
    function withdraw(bytes memory params_) external isFeature {
        _withdrawAsset({amount_: abi.decode(params_, (uint256))});
    }

    function setEMode(uint8 eModeCategoryId_) external onlyOwner {
        aaveV3.delegateSetEMode(eModeCategoryId_, address(asset()), address(borrowToken()));
    }

    /*//////////////////////////////////////////////////////////////
                                GETTERS
    //////////////////////////////////////////////////////////////*/

    function claimableRewards()
        external
        view
        returns (IERC20[] memory _rewardTokens, uint256[] memory _unclaimedAmounts)
    {
        address[] memory _tokens = new address[](2);
        _tokens[0] = address(aTokenDeposit());
        _tokens[1] = address(vdTokenBorrow());

        (_rewardTokens, _unclaimedAmounts) = aaveV3.claimableRewards(_tokens, address(this));
    }

    function aTokenDeposit() public view returns (IAToken) {
        AaveV3BorrowStrategyStorage storage $ = _getAaveV3BorrowStrategyStorage();
        return $._aTokenDeposit;
    }

    /// @inheritdoc IBorrowStrategy
    function borrowToken() public view returns (IERC20) {
        AaveV3BorrowStrategyStorage storage $ = _getAaveV3BorrowStrategyStorage();
        return $._borrowToken;
    }

    function vdTokenBorrow() public view returns (IVariableDebtToken) {
        AaveV3BorrowStrategyStorage storage $ = _getAaveV3BorrowStrategyStorage();
        return $._vdTokenBorrow;
    }

    /// @inheritdoc IBorrowStrategy
    function depositedAmount() public view returns (uint256) {
        if (!isOpen()) return 0;
        return aTokenDeposit().balanceOf(address(this));
    }

    /// @inheritdoc IBorrowStrategy
    function borrowedAmount() public view returns (uint256) {
        if (!isOpen()) return 0;
        return vdTokenBorrow().balanceOf(address(this));
    }
}

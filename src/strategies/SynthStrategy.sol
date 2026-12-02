// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Strategy} from "./Strategy.sol";
import {IMasterOracle} from "src/interfaces/external/IMasterOracle.sol";
import {IDepositToken, ISyntheticToken, IDebtToken, IPool} from "src/interfaces/external/ISynth.sol";
import {IBorrowStrategy} from "src/interfaces/IBorrowStrategy.sol";
import {Synth} from "src/components/Synth.sol";
import {Synth, SynthDelegateCalls} from "src/components/Synth.sol";

contract SynthStrategy is IBorrowStrategy, Strategy {
    using SafeERC20 for IERC20;
    using SynthDelegateCalls for Synth;

    string public constant override NAME = "SynthStrategy";
    Synth immutable synth;

    error AssetNotSupported();
    error InvalidSyntheticToken();

    /*//////////////////////////////////////////////////////////////
                                STORAGE
    //////////////////////////////////////////////////////////////*/

    /// @custom:storage-location erc7201:odyssey.storage.SynthStrategy
    struct SynthStrategyStorage {
        IDepositToken _depositToken;
        ISyntheticToken _syntheticToken;
        IDebtToken _debtToken;
    }

    bytes32 private constant SynthStrategyStorageLocation =
        keccak256(abi.encode(uint256(keccak256("odyssey.storage.SynthStrategy")) - 1)) & ~bytes32(uint256(0xff));

    function _getSynthStrategyStorage() private pure returns (SynthStrategyStorage storage $) {
        bytes32 location = SynthStrategyStorageLocation;
        assembly {
            $.slot := location
        }
    }

    /*//////////////////////////////////////////////////////////////
                              CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    constructor(Synth synth_) {
        if (address(synth_) == address(0)) revert AddressIsNull();

        synth = synth_;
    }

    function _quoteFromLending(address tokenIn_, address tokenOut_, uint256 amountIn_) private view returns (uint256) {
        return synth.quote(address(tokenIn_), address(tokenOut_), amountIn_);
    }

    function _quoteFromMarket(address tokenIn_, address tokenOut_, uint256 amountIn_) private view returns (uint256) {
        IMasterOracle _oracle = _masterOracle();
        if (address(_oracle) != address(0)) {
            return _oracle.quoteUsdToToken(tokenOut_, synth.quoteTokenToUsd(tokenIn_, amountIn_));
        }
        return _quoteFromLending(tokenIn_, tokenOut_, amountIn_);
    }

    /*//////////////////////////////////////////////////////////////
                                 PARAMS
    //////////////////////////////////////////////////////////////*/

    /// @inheritdoc Strategy
    function _setCustomParams(bytes memory _customParams) internal override {
        ISyntheticToken _syntheticToken = abi.decode(_customParams, (ISyntheticToken));

        if (address(_syntheticToken) == address(0)) revert AddressIsNull();

        IPool _pool = synth.pool();

        IDepositToken _depositToken = _pool.depositTokenOf(asset());
        if (address(_depositToken) == address(0)) revert AssetNotSupported();

        IDebtToken _debtToken = _pool.debtTokenOf(_syntheticToken);
        if (address(_debtToken) == address(0)) revert InvalidSyntheticToken();

        SynthStrategyStorage storage $ = _getSynthStrategyStorage();
        $._syntheticToken = _syntheticToken;
        $._depositToken = _depositToken;
        $._debtToken = _debtToken;
    }

    /*//////////////////////////////////////////////////////////////
                               OVERRIDES
    //////////////////////////////////////////////////////////////*/

    /// @inheritdoc IBorrowStrategy
    function open(address asset_, bytes memory customParams_, uint256 depositAmount_, uint256 borrowAmount_) external {
        super.open(abi.encode(abi.encode(asset_), customParams_), abi.encode(depositAmount_, borrowAmount_));
    }

    /// @inheritdoc IBorrowStrategy
    function close(uint256 repayAmount_, uint256 withdrawAmount_) external {
        super.close(abi.encode(repayAmount_, withdrawAmount_));
    }

    /// @inheritdoc IBorrowStrategy
    function push(uint256 depositAmount_, uint256 borrowAmount_) external {
        super.push(abi.encode(depositAmount_, borrowAmount_));
    }

    /// @inheritdoc IBorrowStrategy
    function pull(uint256 repayAmount_, uint256 withdrawAmount_) external {
        super.pull(abi.encode(repayAmount_, withdrawAmount_));
    }

    /// @inheritdoc Strategy
    function _canTransferOut(IERC20 tokenOut_) internal view override returns (bool) {
        return tokenOut_ != depositToken();
    }

    /// @inheritdoc Strategy
    function _totalAllocated() internal view override returns (uint256 _assets) {
        uint256 _deposited = depositedAmount();
        uint256 _debtInAssets = _quoteFromMarket(address(syntheticToken()), address(asset()), borrowedAmount());

        if (_debtInAssets >= _deposited) {
            return 0;
        }

        _assets = _deposited - _debtInAssets;
    }

    /// @inheritdoc Strategy
    function _depositAsset(uint256 amount_) internal override {
        synth.delegateDeposit(depositToken(), amount_);
    }

    /// @inheritdoc Strategy
    function _withdrawAsset(uint256 amount_) internal override returns (uint256 _withdrawn) {
        if (amount_ > 0) {
            return synth.delegateWithdraw(depositToken(), amount_);
        }
    }

    /// @inheritdoc IBorrowStrategy
    /// @dev _minBorrowAmount is zero
    function previewBorrowParams(
        bytes memory positionParams_
    ) external view returns (uint256 _collateralFactor, uint256 _interestRate, uint256 _minBorrowAmount) {
        (bytes memory _genericParams, bytes memory _customParams) = abi.decode(positionParams_, (bytes, bytes));
        IERC20 _asset = abi.decode(_genericParams, (IERC20));
        ISyntheticToken _syntheticToken = abi.decode(_customParams, (ISyntheticToken));
        IPool _pool = synth.pool();

        IDepositToken _depositToken = _pool.depositTokenOf(_asset);
        IDebtToken _debtToken = _pool.debtTokenOf(_syntheticToken);

        _collateralFactor = _depositToken.collateralFactor();
        _interestRate = _debtToken.interestRate();
    }

    /// @inheritdoc IBorrowStrategy
    function ltv() external view override returns (uint256 _ltv) {
        if (!isOpen()) return 0;
        uint256 _debt = borrowedAmount();
        if (_debt == 0) return 0;
        uint256 _debtInAssets = _quoteFromLending(address(syntheticToken()), address(asset()), _debt);
        return (_debtInAssets * 1e18) / depositedAmount();
    }

    /// @inheritdoc IBorrowStrategy
    function collateralFactor() public view override returns (uint256) {
        return depositToken().collateralFactor();
    }

    /// @inheritdoc IBorrowStrategy
    function interestRate() external view override returns (uint256) {
        return debtToken().interestRate();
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

        _depositAsset(_amountIn);
        synth.delegateIssue({debtToken_: debtToken(), amount_: _borrowAmount});
    }

    /// @inheritdoc Strategy
    function _pull(bytes memory params_) internal override {
        (uint256 _repayAmount, uint256 _withdrawAmount) = abi.decode(params_, (uint256, uint256));

        synth.delegateRepay({debtToken_: debtToken(), amount_: _repayAmount});
        _withdrawAsset(_withdrawAmount);
    }

    /// @inheritdoc IBorrowStrategy
    function depositAndBorrow(uint256 depositAmount_, uint256 borrowAmount_) external isFeature {
        _depositAsset(depositAmount_);
        synth.delegateIssue(debtToken(), borrowAmount_);
    }

    /// @inheritdoc IBorrowStrategy
    function repayAndWithdraw(uint256 repayAmount_, uint256 withdrawAmount_) external isFeature {
        synth.delegateRepay(debtToken(), repayAmount_);
        _withdrawAsset(withdrawAmount_);
    }

    /// @inheritdoc IBorrowStrategy
    function deposit(uint256 amount_) external isFeature {
        _depositAsset(amount_);
    }

    /// @inheritdoc IBorrowStrategy
    function borrow(uint256 amount_) external isFeature {
        synth.delegateIssue(debtToken(), amount_);
    }

    /// @inheritdoc IBorrowStrategy
    function repay(uint256 amount_) external isFeature {
        synth.delegateRepay(debtToken(), amount_);
    }

    /// @inheritdoc IBorrowStrategy
    function withdraw(uint256 amount_) external isFeature {
        _withdrawAsset(amount_);
    }

    /*//////////////////////////////////////////////////////////////
                                GETTERS
    //////////////////////////////////////////////////////////////*/

    function depositToken() public view returns (IDepositToken) {
        SynthStrategyStorage storage $ = _getSynthStrategyStorage();
        return $._depositToken;
    }

    function syntheticToken() public view returns (ISyntheticToken) {
        SynthStrategyStorage storage $ = _getSynthStrategyStorage();
        return $._syntheticToken;
    }

    function debtToken() public view returns (IDebtToken) {
        SynthStrategyStorage storage $ = _getSynthStrategyStorage();
        return $._debtToken;
    }

    /// @inheritdoc IBorrowStrategy
    function borrowToken() public view returns (IERC20) {
        return IERC20(syntheticToken());
    }

    /// @inheritdoc IBorrowStrategy
    function depositedAmount() public view returns (uint256) {
        if (!isOpen()) return 0;
        return depositToken().balanceOf(address(this));
    }

    /// @inheritdoc IBorrowStrategy
    function borrowedAmount() public view returns (uint256) {
        if (!isOpen()) return 0;
        return debtToken().balanceOf(address(this));
    }
}

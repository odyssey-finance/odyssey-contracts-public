// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IBorrowStrategy} from "src/interfaces/IBorrowStrategy.sol";
import {BorrowStrategy} from "./BorrowStrategy.sol";
import {Strategy} from "./Strategy.sol";
import {IMasterOracle} from "src/interfaces/external/IMasterOracle.sol";
import {Morpho, MorphoDelegateCalls} from "src/components/Morpho.sol";
import {Id} from "src/interfaces/external/IMorpho.sol";

contract MorphoBorrowStrategy is BorrowStrategy {
    using SafeERC20 for IERC20;
    using MorphoDelegateCalls for Morpho;

    string public constant override NAME = "MorphoBorrowStrategy";
    Morpho public immutable morpho;

    error MarketIdIsNull();
    error InvalidMarketId();
    error InvalidQuoteParams();

    /*//////////////////////////////////////////////////////////////
                                STORAGE
    //////////////////////////////////////////////////////////////*/

    /// @custom:storage-location erc7201:odyssey.storage.MorphoBorrowStrategy
    struct MorphoBorrowStrategyStorage {
        Id _marketId;
        IERC20 _borrowToken;
    }

    bytes32 private constant MorphoBorrowStrategyStorageLocation =
        keccak256(abi.encode(uint256(keccak256("odyssey.storage.MorphoBorrowStrategy")) - 1)) & ~bytes32(uint256(0xff));

    function _getMorphoBorrowStrategyStorage() private pure returns (MorphoBorrowStrategyStorage storage $) {
        bytes32 location = MorphoBorrowStrategyStorageLocation;
        assembly {
            $.slot := location
        }
    }

    /*//////////////////////////////////////////////////////////////
                              CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    constructor(Morpho morpho_) {
        if (address(morpho_) == address(0)) revert AddressIsNull();

        morpho = morpho_;
    }

    /*//////////////////////////////////////////////////////////////
                                 PARAMS
    //////////////////////////////////////////////////////////////*/

    /// @inheritdoc Strategy
    function _setCustomParams(bytes memory _customParams) internal override {
        Id _marketId = Id.wrap(abi.decode(_customParams, (bytes32)));

        if (Id.unwrap(_marketId) == bytes32(0)) revert MarketIdIsNull();

        (address _collateralToken, address _borrowToken) = morpho.getTokens(_marketId);

        if (_collateralToken == address(0) || _borrowToken == address(0) || _collateralToken != address(asset())) {
            revert InvalidMarketId();
        }

        MorphoBorrowStrategyStorage storage $ = _getMorphoBorrowStrategyStorage();
        $._marketId = _marketId;
        $._borrowToken = IERC20(_borrowToken);
    }

    /*//////////////////////////////////////////////////////////////
                               OVERRIDES
    //////////////////////////////////////////////////////////////*/

    /// @inheritdoc Strategy
    function _canTransferOut(IERC20 /*tokenOut_*/) internal pure override returns (bool) {
        return true;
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

    function _quoteFromMarket(address tokenIn_, address tokenOut_, uint256 amountIn_) private view returns (uint256) {
        IMasterOracle _oracle = _masterOracle();
        if (address(_oracle) != address(0)) return _oracle.quote(tokenIn_, tokenOut_, amountIn_);
        if (amountIn_ != borrowedAmount() || tokenIn_ != address(borrowToken()) || tokenOut_ != address(asset()))
            revert InvalidQuoteParams();
        return morpho.borrowedInCollateralValue(marketId(), address(this));
    }

    /// @inheritdoc Strategy
    function _depositAsset(uint256 amount_) internal override {
        morpho.delegateDeposit(marketId(), amount_);
    }

    /// @inheritdoc Strategy
    function _withdrawAsset(uint256 amount_) internal virtual override returns (uint256 _withdrawn) {
        return morpho.delegateWithdraw(marketId(), amount_);
    }

    /// @inheritdoc IBorrowStrategy
    // _minBorrowAmount is zero
    function previewBorrowParams(
        bytes memory positionParams_
    ) external view returns (uint256 _collateralFactor, uint256 _interestRate, uint256 _minBorrowAmount) {
        (, bytes memory _customParams) = abi.decode(positionParams_, (bytes, bytes));
        Id _marketId = Id.wrap(abi.decode(_customParams, (bytes32)));

        _collateralFactor = morpho.collateralFactorOf(_marketId);
        _interestRate = morpho.interestRateOf(_marketId);
    }

    /// @inheritdoc IBorrowStrategy
    function ltv() external view override returns (uint256 _ltv) {
        if (!isOpen()) return 0;
        return morpho.ltv(marketId(), address(this));
    }

    /// @inheritdoc IBorrowStrategy
    function collateralFactor() external view override returns (uint256) {
        return morpho.collateralFactorOf(marketId());
    }

    /// @inheritdoc IBorrowStrategy
    function interestRate() external view override returns (uint256) {
        return morpho.interestRateOf(marketId());
    }

    /// @inheritdoc IBorrowStrategy
    function healthFactor() external view override returns (uint256) {
        return morpho.healthFactorOf(marketId(), address(this));
    }

    /*//////////////////////////////////////////////////////////////
                                FEATURES
    //////////////////////////////////////////////////////////////*/

    /// @inheritdoc Strategy
    function _push(bytes memory params_) internal override {
        (uint256 _amountIn, uint256 _borrowAmount) = abi.decode(params_, (uint256, uint256));

        Id _id = marketId();
        morpho.delegateDeposit(_id, _amountIn);
        morpho.delegateBorrow(_id, _borrowAmount);
    }

    /// @inheritdoc Strategy
    function _pull(bytes memory params_) internal override {
        (uint256 _repayAmount, uint256 _withdrawAmount) = abi.decode(params_, (uint256, uint256));

        morpho.delegateRepay(marketId(), _repayAmount);
        _withdrawAsset(_withdrawAmount);
    }

    /// @inheritdoc IBorrowStrategy
    function depositAndBorrow(uint256 depositAmount_, uint256 borrowAmount_) external isFeature {
        Id _id = marketId();
        morpho.delegateDeposit(_id, depositAmount_);
        morpho.delegateBorrow(_id, borrowAmount_);
    }

    /// @inheritdoc IBorrowStrategy
    function repayAndWithdraw(uint256 repayAmount_, uint256 withdrawAmount_) external isFeature {
        morpho.delegateRepay(marketId(), repayAmount_);
        _withdrawAsset(withdrawAmount_);
    }

    /// @inheritdoc IBorrowStrategy
    function deposit(uint256 amount_) external isFeature {
        _depositAsset(amount_);
    }

    /// @inheritdoc IBorrowStrategy
    function borrow(uint256 amount_) external isFeature {
        morpho.delegateBorrow(marketId(), amount_);
    }

    /// @inheritdoc IBorrowStrategy
    function repay(uint256 amount_) external isFeature {
        morpho.delegateRepay(marketId(), amount_);
    }

    /// @inheritdoc IBorrowStrategy
    function withdraw(uint256 amount_) external isFeature {
        _withdrawAsset(amount_);
    }

    /*//////////////////////////////////////////////////////////////
                                GETTERS
    //////////////////////////////////////////////////////////////*/

    function marketId() public view returns (Id) {
        MorphoBorrowStrategyStorage storage $ = _getMorphoBorrowStrategyStorage();
        return $._marketId;
    }

    /// @inheritdoc IBorrowStrategy
    function borrowToken() public view returns (IERC20) {
        MorphoBorrowStrategyStorage storage $ = _getMorphoBorrowStrategyStorage();
        return $._borrowToken;
    }

    /// @inheritdoc IBorrowStrategy
    function depositedAmount() public view returns (uint256) {
        if (!isOpen()) return 0;
        return morpho.depositedAmount(marketId(), address(this));
    }

    /// @inheritdoc IBorrowStrategy
    function borrowedAmount() public view returns (uint256) {
        if (!isOpen()) return 0;
        return morpho.borrowedAmount(marketId(), address(this));
    }
}

// // SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {AdvancedTransactionExecutor} from "src/executors/advanced-transactions/AdvancedTransactionExecutor.sol";
import {SwapOrderExecutor} from "src/executors/advanced-transactions/SwapOrderExecutor.sol";
import {CallOrderExecutor} from "src/executors/advanced-transactions/CallOrderExecutor.sol";
import {ISwapper} from "src/interfaces/external/ISwapper.sol";
import {IWETH} from "src/interfaces/external/IWETH.sol";
import {IAdvancedTransactionCaller} from "src/interfaces/IAdvancedTransactionCaller.sol";

/// @title SimpleOrderFiller
contract SimpleOrderFiller is IAdvancedTransactionCaller, Ownable {
    using SafeERC20 for IERC20;

    uint256 constant MAX_BPS = 100_00;
    IERC20 internal constant NATIVE_TOKEN = IERC20(0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE);

    enum OrderType {
        SwapOrder,
        CallOrder
    }

    SwapOrderExecutor public immutable swapOrderExecutor;
    CallOrderExecutor public immutable callOrderExecutor;
    ISwapper public immutable swapper;
    IWETH public immutable WETH;

    uint256 public amountOutMinFactor = 105_00;

    error AddressIsNull();
    error CallerIsNotExecutor(address expected, address actual);
    error InvalidOrderType();
    error NotProfitable();
    error AmountOutMinFactorTooLow();

    constructor(
        address owner_,
        SwapOrderExecutor swapOrderExecutor_,
        CallOrderExecutor callOrderExecutor_,
        ISwapper swapper_,
        IWETH weth_
    ) Ownable(owner_) {
        if (
            address(swapOrderExecutor_) == address(0) ||
            address(callOrderExecutor_) == address(0) ||
            address(swapper_) == address(0) ||
            address(weth_) == address(0)
        ) {
            revert AddressIsNull();
        }

        swapOrderExecutor = swapOrderExecutor_;
        callOrderExecutor = callOrderExecutor_;
        swapper = swapper_;
        WETH = weth_;
    }

    function fill(OrderType orderType_, AdvancedTransactionExecutor.Order memory order_) external {
        uint256 _gasleftBefore = gasleft();
        uint256 _ethBalanceBefore = address(this).balance;

        if (orderType_ == OrderType.CallOrder) {
            callOrderExecutor.fill(order_, "");
        } else {
            swapOrderExecutor.fill(order_, abi.encode(OrderType.SwapOrder, order_.smartAccount, order_.additionalData));
        }

        _swap(order_.incentive.token, NATIVE_TOKEN, order_.incentive.amount, 0);
        uint256 _outcomeInEth = address(this).balance - _ethBalanceBefore;
        _transferAsset(NATIVE_TOKEN, msg.sender, _outcomeInEth);
        uint256 _txCost = (tx.gasprice * (_gasleftBefore - gasleft()) * amountOutMinFactor) / MAX_BPS;
        if (_outcomeInEth < _txCost) revert NotProfitable();
    }

    function callback(bytes memory data_) external override {
        if (msg.sender != address(swapOrderExecutor))
            revert CallerIsNotExecutor(address(swapOrderExecutor), msg.sender);

        (OrderType _orderType, address _smartAccount, bytes memory _data) = abi.decode(
            data_,
            (OrderType, address, bytes)
        );

        if (_orderType != OrderType.SwapOrder) revert InvalidOrderType();

        SwapOrderExecutor.AdditionalData memory _o = abi.decode(_data, (SwapOrderExecutor.AdditionalData));

        uint256 _amountIn = Math.min(_o.amountIn, _balance(_o.tokenIn));
        uint256 _amountOut = _swap(_o.tokenIn, _o.tokenOut, _amountIn, _o.amountOutMin);

        _transferAsset(IERC20(_o.tokenOut), _smartAccount, _o.amountOutMin);

        _swap(_o.tokenOut, NATIVE_TOKEN, _amountOut - _o.amountOutMin, 0);
    }

    function _swap(
        IERC20 tokenIn_,
        IERC20 tokenOut_,
        uint256 amountIn_,
        uint256 amountOutMin_
    ) private returns (uint256 _amountOut) {
        return _swap(tokenIn_, tokenOut_, amountIn_, amountOutMin_, address(this));
    }

    function _swap(
        IERC20 tokenIn_,
        IERC20 tokenOut_,
        uint256 amountIn_,
        uint256 amountOutMin_,
        address receiver_
    ) private returns (uint256 _amountOut) {
        if (tokenIn_ == tokenOut_) {
            return amountIn_;
        }
        if (tokenOut_ == NATIVE_TOKEN) {
            require(receiver_ == address(this), "Receiver must be this contract");
        }

        if (tokenIn_ == NATIVE_TOKEN) {
            WETH.deposit{value: amountIn_}();
        }

        IERC20 _tokenIn = tokenIn_ == NATIVE_TOKEN ? WETH : tokenIn_;
        IERC20 _tokenOut = tokenOut_ == NATIVE_TOKEN ? WETH : tokenOut_;

        _tokenIn.forceApprove(address(swapper), amountIn_);
        _amountOut = swapper.swapExactInput(address(_tokenIn), address(_tokenOut), amountIn_, amountOutMin_, receiver_);

        if (tokenOut_ == NATIVE_TOKEN) {
            WETH.withdraw(_amountOut);
        }
    }

    function _balance(IERC20 token_) private view returns (uint256) {
        return token_ == NATIVE_TOKEN ? address(this).balance : token_.balanceOf(address(this));
    }

    function _transferAsset(IERC20 _asset, address _receiver, uint256 _amount) private {
        if (_amount == 0) return;

        if (_asset == NATIVE_TOKEN) {
            (bool success, ) = _receiver.call{value: _amount}("");
            require(success, "Transfer failed");
        } else {
            _asset.safeTransfer(_receiver, _amount);
        }
    }

    function withdraw(IERC20 token_, address to_, uint256 amount_) external onlyOwner {
        _transferAsset(token_, to_, amount_);
    }

    function updateAmountOutMinFactor(uint256 amountOutMinFactor_) external onlyOwner {
        if (amountOutMinFactor_ < MAX_BPS) revert AmountOutMinFactorTooLow();
        amountOutMinFactor = amountOutMinFactor_;
    }

    receive() external payable {}
}

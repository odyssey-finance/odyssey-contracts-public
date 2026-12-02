// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {SwapParams} from "./components/SwapAggregator.sol";
import {ISwapper} from "./interfaces/external/ISwapper.sol";
import {ISwapAggregator} from "./interfaces/ISwapAggregator.sol";

contract TwoPathsExecutor is ReentrancyGuard, Ownable {
    using Address for address;
    using SafeERC20 for IERC20;

    ISwapAggregator public swapAggregator;
    ISwapper public swapper;

    event SwapAggregatorUpdated(ISwapAggregator indexed previous, ISwapAggregator indexed current);
    event SwapperUpdated(ISwapper indexed previous, ISwapper indexed current);

    error AddressIsNull();
    error NoCallData();
    error InvalidExecutor();
    error InvalidInnerSwapsLength();
    error SwapperIsNotSecondExecutor();
    error SwapperCallDataNotNull();
    error InvalidSwapperAmountIn();
    error InvalidReceiver(address expected, address actual);
    error InvalidPaths(IERC20 tokenOut0, IERC20 tokenIn1);
    error AmountOutTooLow(uint256 index, uint256 min, uint256 actual);

    constructor(address owner_) Ownable(owner_) {}

    function swap(SwapParams[] memory swaps_) external nonReentrant {
        if (swaps_.length != 2) revert InvalidInnerSwapsLength();

        SwapParams memory _swap0 = swaps_[0];
        SwapParams memory _swap1 = swaps_[1];

        address _executor0 = swapAggregator.getExecutor(swaps_[0].executorIndex);
        address _executor1 = swapAggregator.getExecutor(swaps_[1].executorIndex);

        if (_swap0.receiver != address(this)) revert InvalidReceiver(address(this), _swap0.receiver);
        if (_swap0.callData.length == 0) revert NoCallData();
        if (_swap0.tokenOut != _swap1.tokenIn) revert InvalidPaths(_swap0.tokenOut, _swap1.tokenIn);
        if (_executor1 != address(swapper)) revert SwapperIsNotSecondExecutor();
        if (_swap1.callData.length > 0) revert SwapperCallDataNotNull();
        if (_swap1.amountIn != type(uint256).max) revert InvalidSwapperAmountIn();
        if (_swap1.receiver != msg.sender) revert InvalidReceiver(msg.sender, _swap1.receiver);

        uint256 _tokenIn0Before = _swap0.tokenIn.balanceOf(address(this));
        uint256 _tokenOut0Before = _swap0.tokenOut.balanceOf(address(this));

        _swap0.tokenIn.safeTransferFrom(msg.sender, address(this), _swap0.amountIn);

        _swap0.tokenIn.forceApprove(_executor0, _swap0.amountIn);
        _executor0.functionCall(_swap0.callData);
        _swap0.tokenIn.forceApprove(_executor0, 0);

        uint256 _amountIn1 = _swap0.tokenOut.balanceOf(address(this)) - _tokenOut0Before;

        if (_amountIn1 < _swap0.amountOutMin) revert AmountOutTooLow(0, _swap0.amountOutMin, _amountIn1);

        _swap1.tokenIn.forceApprove(address(swapper), _amountIn1);
        swapper.swapExactInput({
            tokenIn_: address(_swap1.tokenIn),
            tokenOut_: address(_swap1.tokenOut),
            amountIn_: _amountIn1,
            amountOutMin_: _swap1.amountOutMin,
            receiver_: _swap1.receiver
        });
        _swap1.tokenIn.forceApprove(address(swapper), 0);

        uint256 _tokenIn0After = _swap0.tokenIn.balanceOf(address(this));

        if (_tokenIn0After > _tokenIn0Before) {
            uint256 _amountInRefund = _tokenIn0After - _tokenIn0Before;
            _swap0.tokenIn.safeTransfer(_swap1.refundAddress, _amountInRefund);
        }
    }

    function updateSwapAggregator(ISwapAggregator new_) external onlyOwner {
        if (address(new_) == address(0)) revert AddressIsNull();

        ISwapAggregator _previous = swapAggregator;
        swapAggregator = new_;

        emit SwapAggregatorUpdated(_previous, new_);
    }

    function updateSwapper(ISwapper new_) external onlyOwner {
        if (address(new_) == address(0)) revert AddressIsNull();

        ISwapper _previous = swapper;
        swapper = new_;

        emit SwapperUpdated(_previous, new_);
    }
}

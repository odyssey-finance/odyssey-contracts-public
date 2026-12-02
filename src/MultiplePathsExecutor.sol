// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {SwapParams} from "./components/SwapAggregator.sol";
import {ISwapAggregator} from "./interfaces/ISwapAggregator.sol";

contract MultiplePathsExecutor is ReentrancyGuard, Ownable {
    using Address for address;
    using SafeERC20 for IERC20;

    ISwapAggregator public swapAggregator;

    event SwapAggregatorUpdated(ISwapAggregator indexed previous, ISwapAggregator indexed current);

    error AddressIsNull();
    error InvalidInnerSwapsLength();
    error InvalidReceiver(uint256 index, address expected, address actual);
    error InvalidPaths(uint256 index, IERC20 tokenOut0, IERC20 tokenIn1);
    error AmountOutTooLow(uint256 index, uint256 min, uint256 actual);
    error AmountInTooLow(uint256 index, uint256 expected, uint256 actual);

    constructor(address owner_) Ownable(owner_) {}

    function swap(SwapParams memory outerSwap_) external nonReentrant {
        SwapParams[] memory _swaps = abi.decode(outerSwap_.callData, (SwapParams[]));
        address _refundAddress = outerSwap_.refundAddress;

        uint256 _len = _swaps.length;
        if (_len < 2) revert InvalidInnerSwapsLength();

        SwapParams memory _swap0 = _swaps[0];
        _swap0.tokenIn.safeTransferFrom(msg.sender, address(this), _swap0.amountIn);

        for (uint256 i; i < _len; ++i) {
            SwapParams memory _swap = _swaps[i];
            address _executor = swapAggregator.getExecutor(_swap.executorIndex);

            if (i < _len - 1) {
                if (_swap.receiver != address(this)) revert InvalidReceiver(i, address(this), _swap.receiver);
                SwapParams memory _next = _swaps[i + 1];
                if (_swap.tokenOut != _next.tokenIn) revert InvalidPaths(i, _swap.tokenOut, _next.tokenIn);
            }
            uint256 _tokenInBefore = _swap.tokenIn.balanceOf(address(this));
            if (_tokenInBefore < _swap.amountIn) revert AmountInTooLow(i, _swap.amountIn, _tokenInBefore);

            uint256 _tokenOutBefore = _swap.tokenOut.balanceOf(_swap.receiver);

            _swap.tokenIn.forceApprove(_executor, _swap.amountIn);
            _executor.functionCall(_swap.callData);
            _swap.tokenIn.forceApprove(_executor, 0);

            uint256 _tokenInAfter = _swap.tokenIn.balanceOf(address(this));
            uint256 _tokenOutAfter = _swap.tokenOut.balanceOf(_swap.receiver);
            uint256 _amountOut = _tokenOutAfter - _tokenOutBefore;
            if (_amountOut < _swap.amountOutMin) revert AmountOutTooLow(i, _swap.amountOutMin, _amountOut);

            if (_tokenInAfter > 0) {
                // Note: Send any amountIn refund from the swap or any existent balance sitting on the contract
                _swap.tokenIn.safeTransfer(_refundAddress, _tokenInAfter);
            }
        }
    }

    function updateSwapAggregator(ISwapAggregator new_) external onlyOwner {
        if (address(new_) == address(0)) revert AddressIsNull();

        ISwapAggregator _current = swapAggregator;
        swapAggregator = new_;

        emit SwapAggregatorUpdated(_current, new_);
    }
}

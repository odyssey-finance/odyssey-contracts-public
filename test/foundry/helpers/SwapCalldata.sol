// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {SwapParams} from "src/components/SwapAggregator.sol";
import {ISwapper} from "src/interfaces/external/ISwapper.sol";

enum SwapAggregator {
    OneInch,
    Matcha0x,
    Swapper,
    LiFi,
    Pendle
}

error InvalidAggregator();

contract SwapCalldataHelper is Test {
    using Strings for uint256;

    function prepareSwapParams(
        IERC20 tokenIn_,
        IERC20 tokenOut_,
        uint256 amountIn_,
        address receiver_,
        SwapAggregator aggregator
    ) public returns (SwapParams memory _swapParams) {
        if (address(tokenIn_) == address(0) || address(tokenOut_) == address(0)) {
            return
                SwapParams({
                    executorIndex: 0,
                    tokenIn: IERC20(address(0)),
                    tokenOut: IERC20(address(0)),
                    amountIn: 0,
                    amountOutMin: 0,
                    receiver: address(0),
                    refundAddress: address(0),
                    callData: ""
                });
        }

        bytes memory _callData;

        uint8 executorIndex;

        if (aggregator == SwapAggregator.Swapper) {
            executorIndex = 2;
            _callData = _getSwapperCallData(tokenIn_, tokenOut_, amountIn_, receiver_);
        } else if (aggregator == SwapAggregator.Matcha0x) {
            executorIndex = 1;
            _callData = _getMatcha0xCallData(tokenIn_, tokenOut_, amountIn_, receiver_);
        } else if (aggregator == SwapAggregator.LiFi) {
            executorIndex = 3;
            _callData = _getLiFiCallData(tokenIn_, tokenOut_, amountIn_, receiver_);
        } else if (aggregator == SwapAggregator.Pendle) {
            executorIndex = 4;
            _callData = _getPendleCallData(tokenIn_, tokenOut_, amountIn_, receiver_);
        } else {
            revert InvalidAggregator();
        }

        return
            SwapParams({
                executorIndex: executorIndex,
                tokenIn: tokenIn_,
                tokenOut: tokenOut_,
                amountIn: amountIn_,
                amountOutMin: 0,
                receiver: receiver_,
                refundAddress: receiver_,
                callData: _callData
            });
    }

    function _getSwapperCallData(
        IERC20 tokenIn_,
        IERC20 tokenOut_,
        uint256 amountIn_,
        address receiver_
    ) internal pure returns (bytes memory) {
        return
            abi.encodeCall(ISwapper.swapExactInput, (address(tokenIn_), address(tokenOut_), amountIn_, 0, receiver_));
    }

    function _getMatcha0xCallData(
        IERC20 tokenIn_,
        IERC20 tokenOut_,
        uint256 amountIn_,
        address receiver_
    ) internal returns (bytes memory) {
        string[] memory cmd = new string[](7);
        cmd[0] = "bash";
        cmd[1] = "test/foundry/scripts/getMatchaSwapCalldata.sh";
        cmd[2] = Strings.toHexString(uint256(uint160(address(tokenOut_))), 20); // buyToken
        cmd[3] = amountIn_.toString(); // sellAmount
        cmd[4] = block.chainid.toString(); // chainId
        cmd[5] = Strings.toHexString(uint256(uint160(address(tokenIn_))), 20); // sellToken
        cmd[6] = Strings.toHexString(uint256(uint160(address(receiver_))), 20); // taker

        bytes memory res = vm.ffi(cmd);
        (, bytes memory callData) = abi.decode(res, (address, bytes));

        return callData;
    }

    function _getLiFiCallData(
        IERC20 tokenIn_,
        IERC20 tokenOut_,
        uint256 amountIn_,
        address receiver_
    ) internal returns (bytes memory) {
        string[] memory cmd = new string[](7);
        cmd[0] = "bash";
        cmd[1] = "test/foundry/scripts/getLiFiSwapCalldata.sh";
        cmd[2] = block.chainid.toString(); // chainId
        cmd[3] = Strings.toHexString(uint256(uint160(address(tokenIn_))), 20); // fromToken
        cmd[4] = amountIn_.toString(); // fromAmount
        cmd[5] = Strings.toHexString(uint256(uint160(address(tokenOut_))), 20); // toToken
        cmd[6] = Strings.toHexString(uint256(uint160(address(receiver_))), 20); // toAddress

        bytes memory res = vm.ffi(cmd);
        (, bytes memory callData) = abi.decode(res, (address, bytes));

        return callData;
    }

    function _getPendleCallData(
        IERC20 tokenIn_,
        IERC20 tokenOut_,
        uint256 amountIn_,
        address receiver_
    ) internal returns (bytes memory) {
        string[] memory cmd = new string[](7);
        cmd[0] = "bash";
        cmd[1] = "test/foundry/scripts/getPendleSwapCalldata.sh";
        cmd[2] = block.chainid.toString(); // chainId
        cmd[3] = Strings.toHexString(uint256(uint160(address(tokenIn_))), 20); // tokenIn
        cmd[4] = amountIn_.toString(); // amountIn
        cmd[5] = Strings.toHexString(uint256(uint160(address(tokenOut_))), 20); // tokenOut
        cmd[6] = Strings.toHexString(uint256(uint160(address(receiver_))), 20); // receiver

        bytes memory res = vm.ffi(cmd);
        (, bytes memory callData) = abi.decode(res, (address, bytes));

        return callData;
    }
}

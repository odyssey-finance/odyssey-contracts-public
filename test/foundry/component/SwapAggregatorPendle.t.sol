// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {MainnetAddresses as Addresses} from "../helpers/MainnetAddresses.sol";
import {SwapParams, SwapAggregator} from "src/components/SwapAggregator.sol";

contract SwapAggregator_Pendle_Test is Test {
    SwapAggregator swapAggregator;

    address pendleRouter = address(0x888888888889758F76e7103c6CbF23ABbF58F946);
    address alice = address(111111);

    IERC20 WETH = IERC20(Addresses.WETH);
    IERC20 PT_stETH_25DEC2025 = IERC20(Addresses.PT_stETH_25DEC2025);
    uint256 _amountIn = 1 ether;

    function setUp() public {
        // Swap calldata from Pendle is fetched around block number 23976802 of Ethereum Mainnet
        vm.createSelectFork(vm.envString("FORK_NODE_URL"), 23976802);

        swapAggregator = new SwapAggregator(
            address(1234),
            address(0),
            address(0),
            address(0),
            pendleRouter,
            address(0),
            address(0)
        );

        // Account setup
        deal(address(Addresses.WETH), address(swapAggregator), _amountIn);
    }

    function testSwapAggregator_forPendle() public {
        // given
        uint256 _ptStEthBalanceBefore = PT_stETH_25DEC2025.balanceOf(alice);
        uint256 _wethBalanceBefore = WETH.balanceOf(address(swapAggregator));
        assertEq(_wethBalanceBefore, _amountIn);

        /**
         * Pendle API call was used to get quote for below data.
         * fromChain=1
         * fromAmount=1000000000000000000 // 1 WETH
         * fromToken=0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2 // WETH
         * fromAddress=0x000000000000000000000000000000000001B207 // alice
         * toChain=1
         * toToken=0xf99985822fb361117FCf3768D34a6353E6022F5F // PT-stETH-25DEC2025
         * slippage=0.03 // 3% slippage
         *
         *
         * curl 'https://api-v2.pendle.finance/core/v2/sdk/1/convert?receiver=0x000000000000000000000000000000000001B207&slippage=0.03&tokensIn=0xc02aaa39b223fe8d0a0e5c4f27ead9083c756cc2&amountsIn=1000000000000000000&tokensOut=0xf99985822fb361117fcf3768d34a6353e6022f5f'
         *
         * `tx.data` from respose will be used as callData in Swap Params.
         */
        bytes
            memory callData = hex"c81f847a000000000000000000000000000000000000000000000000000000000001b207000000000000000000000000c374f7ec85f8c7de3207a10bb1978ba104bda3b20000000000000000000000000000000000000000000000000d79feef3f7da62b00000000000000000000000000000000000000000000000006f2592ec9a26ac40000000000000000000000000000000000000000000000000ffa33853628c25d0000000000000000000000000000000000000000000000000de4b25d9344d589000000000000000000000000000000000000000000000000000000000000001e000000000000000000000000000000000000000000000000000009184e72a00000000000000000000000000000000000000000000000000000000000000001400000000000000000000000000000000000000000000000000000000000000280000000000000000000000000c02aaa39b223fe8d0a0e5c4f27ead9083c756cc20000000000000000000000000000000000000000000000000de0b6b3a76400000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000a0000000000000000000000000000000000000000000000000000000000000000300000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000080000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000a000000000000000000000000000000000000000000000000000000000000000c000000000000000000000000000000000000000000000000000000000000000e0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000";
        SwapParams memory swapParams = SwapParams({
            executorIndex: 4,
            tokenIn: WETH,
            tokenOut: PT_stETH_25DEC2025,
            amountIn: _amountIn,
            amountOutMin: 0,
            receiver: alice,
            refundAddress: alice,
            callData: callData
        });
        // when
        swapAggregator.swap(swapParams);

        // then
        uint256 _ptStEthBalanceAfter = PT_stETH_25DEC2025.balanceOf(alice);
        assertGt(_ptStEthBalanceAfter, _ptStEthBalanceBefore);

        uint256 _wethBalanceAfter = WETH.balanceOf(address(swapAggregator));
        assertEq(_wethBalanceAfter, 0);
    }
}

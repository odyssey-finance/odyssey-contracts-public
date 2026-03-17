// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {Script, console} from "forge-std/Script.sol";
import {CallOrdersFillerUsingUniV2} from "src/samples/CallOrdersFillerUsingUniV2.sol";
import {SwapOrdersFillerUsingUniV2} from "src/samples/SwapOrdersFillerUsingUniV2.sol";
import {IWETH} from "src/interfaces/external/IWETH.sol";
import {IUniswapV2Router} from "src/interfaces/external/IUniswapV2.sol";

// This deployment is strictly for OP mainnet only for testing purposes only
contract DeploySamplesScript is Script {
    CallOrdersFillerUsingUniV2 public callOrdersFillerUsingUniV2;
    SwapOrdersFillerUsingUniV2 public swapOrdersFillerUsingUniV2;

    function setUp() public {}

    IUniswapV2Router uniswapV2Router = IUniswapV2Router(0x4A7b5Da61326A6379179b40d00F57E5bbDC962c2);
    IWETH constant weth = IWETH(0x4200000000000000000000000000000000000006);

    function run() public {
        vm.startBroadcast();

        callOrdersFillerUsingUniV2 = new CallOrdersFillerUsingUniV2(uniswapV2Router, weth);
        console.log("CallOrdersFillerUsingUniV2 deployed to: ", address(callOrdersFillerUsingUniV2));
        swapOrdersFillerUsingUniV2 = new SwapOrdersFillerUsingUniV2(uniswapV2Router, weth);
        console.log("SwapOrdersFillerUsingUniV2 deployed to: ", address(swapOrdersFillerUsingUniV2));

        vm.stopBroadcast();
    }
}

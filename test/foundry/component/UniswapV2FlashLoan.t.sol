// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {FlashLoanExecutorMock} from "src/mock/FlashLoanExecutorMock.sol";
import {UniswapV2FlashLoan} from "src/components/flash-loan/UniswapV2FlashLoan.sol";
import {IUniswapV2Router} from "src/interfaces/external/IUniswapV2.sol";
import {MainnetAddresses as Addresses} from "../helpers/MainnetAddresses.sol";

contract UniswapV2FlashLoan_Test is Test {
    IUniswapV2Router constant UNISWAP_ROUTER = IUniswapV2Router(Addresses.UNISWAP_V2_ROUTER);
    IUniswapV2Router constant SUSHISWAP_ROUTER = IUniswapV2Router(Addresses.SUSHISWAP_ROUTER);
    address constant SECONDARY_TOKEN_B = address(Addresses.USDC);
    UniswapV2FlashLoan uniswapLender;
    UniswapV2FlashLoan sushiswapLender;

    function setUp() public {
        vm.createSelectFork(vm.envString("FORK_NODE_URL"), vm.envUint("FORK_BLOCK_NUMBER"));

        uniswapLender = new UniswapV2FlashLoan(UNISWAP_ROUTER, SECONDARY_TOKEN_B);
        sushiswapLender = new UniswapV2FlashLoan(SUSHISWAP_ROUTER, SECONDARY_TOKEN_B);
    }

    function test_uniswap_dai() public {
        FlashLoanExecutorMock borrower = new FlashLoanExecutorMock(uniswapLender);
        assertFalse(borrower.executed());
        borrower.start(address(Addresses.DAI), 100e18);
        assertTrue(borrower.executed());
    }

    function test_uniswap_weth() public {
        FlashLoanExecutorMock borrower = new FlashLoanExecutorMock(uniswapLender);
        assertFalse(borrower.executed());
        borrower.start(address(Addresses.WETH), 1e18);
        assertTrue(borrower.executed());
    }

    function test_uniswap_usdc() public {
        FlashLoanExecutorMock borrower = new FlashLoanExecutorMock(uniswapLender);
        assertFalse(borrower.executed());
        borrower.start(address(Addresses.USDC), 100e6);
        assertTrue(borrower.executed());
    }

    function test_sushiswap_dai() public {
        FlashLoanExecutorMock borrower = new FlashLoanExecutorMock(sushiswapLender);
        assertFalse(borrower.executed());
        borrower.start(address(Addresses.DAI), 100e18);
        assertTrue(borrower.executed());
    }

    function test_sushiswap_weth() public {
        FlashLoanExecutorMock borrower = new FlashLoanExecutorMock(sushiswapLender);
        assertFalse(borrower.executed());
        borrower.start(address(Addresses.WETH), 1e18);
        assertTrue(borrower.executed());
    }

    function test_sushiswap_usdc() public {
        FlashLoanExecutorMock borrower = new FlashLoanExecutorMock(sushiswapLender);
        assertFalse(borrower.executed());
        borrower.start(address(Addresses.USDC), 100e6);
        assertTrue(borrower.executed());
    }
}

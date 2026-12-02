// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {FlashLoanERC7579Executor, FlashLoanExecutor, ERC7579Executor} from "src/executors/flash-loan/FlashLoanERC7579Executor.sol";
import {SwapParams, SwapAggregator} from "src/components/SwapAggregator.sol";
import {ERC20Mock} from "src/mock/ERC20Mock.sol";
import {Execution} from "kernel/types/Structs.sol";
import {FlashLenderMock} from "src/mock/FlashLenderMock.sol";
import {FlashLoanComponentMock} from "src/mock/FlashLoanComponentMock.sol";
import {SwapAggregatorExecutorMock} from "src/mock/SwapAggregatorExecutorMock.sol";
import {SwapAggregatorMock} from "src/mock/SwapAggregatorMock.sol";

contract FlashLoanExecutor_Test is Test {
    using Address for address payable;

    ERC20Mock token;
    FlashLenderMock lenderA;
    FlashLoanComponentMock componentA;
    FlashLenderMock lenderB;
    FlashLoanComponentMock componentB;
    SwapAggregatorExecutorMock swapperExecutorMock;
    SwapAggregatorMock swapAggregator;
    FlashLoanExecutor fle;

    address alice = address(0x123);
    address bob = address(0x456);

    function setUp() public {
        token = new ERC20Mock();

        swapperExecutorMock = new SwapAggregatorExecutorMock();

        swapAggregator = new SwapAggregatorMock(address(swapperExecutorMock));

        lenderA = new FlashLenderMock();
        componentA = new FlashLoanComponentMock(lenderA);

        lenderB = new FlashLenderMock();
        componentB = new FlashLoanComponentMock(lenderB);

        FlashLoanExecutor.FlashLender[] memory lenders = new FlashLoanExecutor.FlashLender[](2);
        lenders[0] = FlashLoanExecutor.FlashLender({callbackSender: address(lenderA), component: address(componentA)});
        lenders[1] = FlashLoanExecutor.FlashLender({callbackSender: address(lenderB), component: address(componentB)});

        fle = new FlashLoanERC7579Executor(SwapAggregator(address(swapAggregator)), lenders);

        // This avoids FLE to revert when touching alice's EOA
        vm.mockCall(alice, abi.encodeWithSignature("executeFromExecutor(bytes32,bytes)"), abi.encode(""));
    }

    function test_receiveETH_duringFlashLoan() external {
        // given
        deal(address(token), address(lenderA), 1e18);
        uint256 _ethAmount = 1 ether;
        uint256 _before = alice.balance;
        swapperExecutorMock.updateNativeEthPositiveSlippageAmount(_ethAmount);

        // when
        Execution[] memory executions = new Execution[](0);

        // mock params just to trigger mock swapper that will send native ETH to the FLE
        SwapParams memory zapParams = SwapParams(
            0,
            token,
            token,
            1e18,
            0,
            address(fle),
            address(fle),
            abi.encodeCall(SwapAggregatorExecutorMock.swap, ())
        );

        vm.startPrank(alice);
        ERC7579Executor(address(fle)).onInstall(hex"");
        fle.start(token, 1e18, address(fle), zapParams, executions, alice);
        vm.stopPrank();

        // then
        assertEq(alice.balance, _before + _ethAmount);
    }

    function test_receiveETH_revertsWhenNoActiveFlashLoan() external {
        // when/then: sending ETH outside flash loan flow should revert
        vm.expectRevert(FlashLoanExecutor.NativeTransferNotAllowed.selector);
        payable(address(fle)).sendValue(1 ether);
    }

    function test_getRepayAmount_whenLiquidityIsNotEnough() external {
        // given
        deal(address(token), address(lenderA), 1_000e18);
        deal(address(token), address(lenderB), 10_000e18);
        lenderA.updateFeeBps(1_00);
        lenderB.updateFeeBps(5_00);

        // when
        uint256 feeA = fle.getRepayAmount(address(token), 500e18);
        uint256 feeB = fle.getRepayAmount(address(token), 5_000e18);

        // then
        assertEq(feeA, 505e18);
        assertEq(feeB, 5_250e18);
    }
}

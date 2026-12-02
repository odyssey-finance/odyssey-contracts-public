// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {PositionRegistry} from "src/PositionRegistry.sol";
import {ISwapper} from "src/interfaces/external/ISwapper.sol";
import {IMasterOracle} from "src/interfaces/external/IMasterOracle.sol";
import {IPositionRegistry} from "src/interfaces/IPositionRegistry.sol";
import {Strategy, IStrategy} from "src/strategies/Strategy.sol";
import {FlashLoanExecutor, FlashLoanERC7579Executor} from "src/executors/flash-loan/FlashLoanERC7579Executor.sol";
import {KernelHelper} from "../helpers/KernelHelper.sol";
import {Addresses} from "../helpers/Addresses.sol";
import {IBorrowToYieldStrategy} from "src/interfaces/IBorrowToYieldStrategy.sol";
import {SwapAggregator} from "src/components/SwapAggregator.sol";

abstract contract BorrowToYieldStrategyTestBase is Test {
    using Address for address;

    uint256 constant MAX_BPS = 100_00;

    uint256 constant STRATEGY_ID = 1;

    IERC20 DEPOSIT_TOKEN;
    IERC20 BORROW_TOKEN;
    IERC20 REWARD_TOKEN;

    uint256 AMOUNT_IN;
    uint256 LEVERAGE_X;

    IBorrowToYieldStrategy internal strategy;
    IBorrowToYieldStrategy internal position;

    IMasterOracle oracle;
    ISwapper swapper;
    SwapAggregator swapAggregator;

    FlashLoanExecutor executor;
    KernelHelper kernelHelper;

    address alice;
    uint256 alicePk;
    address smartAccount;

    address positionRegistry = address(0xB);
    address feeCollector = address(0xC);
    address feePolicy = address(0xD);

    function setUp() public virtual {
        vm.createSelectFork(vm.envString("FORK_NODE_URL"), vm.envUint("FORK_BLOCK_NUMBER"));

        kernelHelper = new KernelHelper();
        (alice, alicePk) = makeAddrAndKey("alice");
        smartAccount = Addresses.KERNEL_FACTORY.createAccount(kernelHelper.buildInitData(alice), 0);

        _customSetUp();

        swapAggregator = new SwapAggregator(
            address(swapper),
            address(0),
            address(0),
            address(0),
            address(0),
            address(0),
            address(0)
        );

        FlashLoanExecutor.FlashLender[] memory _lenders = _getFlashLenders();
        if (_lenders.length > 0) {
            executor = new FlashLoanERC7579Executor(swapAggregator, _lenders);

            kernelHelper.installModule(alice, alicePk, address(executor));
        }

        // Position Registry
        vm.mockCall(positionRegistry, abi.encodeWithSignature("oracle()"), abi.encode(oracle));
        vm.mockCall(positionRegistry, abi.encodeWithSignature("feeCollector()"), abi.encode(feeCollector));
        vm.mockCall(positionRegistry, abi.encodeWithSignature("swapAggregator()"), abi.encode(swapAggregator));
        vm.mockCall(positionRegistry, abi.encodeWithSignature("swapper()"), abi.encode(swapper));
        vm.mockCall(
            positionRegistry,
            abi.encodeWithSignature("feePolicyOf(uint256)", STRATEGY_ID),
            abi.encode(feePolicy)
        );
        vm.mockCall(positionRegistry, abi.encodeWithSignature("isKeeper(address)"), abi.encode(true));
        vm.mockCall(
            positionRegistry,
            abi.encodeWithSelector(IPositionRegistry.isUsingMasterOracle.selector),
            abi.encode(false)
        );

        // Fee Policy
        vm.mockCall(feePolicy, abi.encodeWithSignature("quoteAllocatedInFee(uint256)"), abi.encode(0));
        vm.mockCall(feePolicy, abi.encodeWithSignature("quoteAllocatedOutFee(uint256)"), abi.encode(0));
        vm.mockCall(feePolicy, abi.encodeWithSignature("quoteTimeBasedFee()"), abi.encode(0));

        _deployStrategyImpl();

        position = IBorrowToYieldStrategy(
            address(
                new ERC1967Proxy{salt: bytes32(0)}(
                    address(strategy),
                    abi.encodeWithSignature(
                        "initialize(uint256,address,address)",
                        STRATEGY_ID,
                        smartAccount,
                        positionRegistry
                    )
                )
            )
        );
    }

    function _customSetUp() internal virtual {}

    function _getFlashLenders() internal virtual returns (FlashLoanExecutor.FlashLender[] memory);

    function _deployStrategyImpl() internal virtual;

    function _open(uint256 depositAmount_, uint256 borrowAmount_) internal virtual;

    function _close() internal virtual;

    function _push(uint256 depositAmount_, uint256 borrowAmount_) internal virtual;

    function _pull(uint256 vPoolShares_, uint256 withdrawAmount_) internal virtual;

    function _claim() internal virtual {}

    function _depositAndBorrow(uint256 depositAmount_, uint256 borrowAmount_) internal virtual;

    function _repayAndWithdraw(uint256 repayAmount_, uint256 withdrawAmount_) internal virtual;

    function _deposit(uint256 depositAmount_) internal virtual;

    function _withdraw(uint256 withdrawAmount_) internal virtual;

    function _borrow(uint256 borrowAmount_) internal virtual;

    function _repay(uint256 repayAmount_) internal virtual;

    function _depositToYield(uint256 amount_) internal virtual;

    function _withdrawFromYield(uint256 amount_) internal virtual;

    /*//////////////////////////////////////////////////////////////
                                FEATURES
    //////////////////////////////////////////////////////////////*/

    function test_open() public virtual {
        // given
        assertFalse(position.isOpen());
        assertEq(position.totalAllocated(), 0);

        // when
        uint256 _borrowAmount = oracle.quote(
            address(DEPOSIT_TOKEN),
            address(BORROW_TOKEN),
            (AMOUNT_IN * 20_00) / MAX_BPS
        );

        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open(AMOUNT_IN, _borrowAmount);

        // then
        uint256 _expectedLTV = 0.2e18;

        assertTrue(position.isOpen());
        assertApproxEqAbs(position.ltv(), _expectedLTV, 0.005e18);
        assertApproxEqRel(position.borrowedAmount(), _borrowAmount, 0.01e18);
        assertApproxEqRel(position.depositedAmount(), AMOUNT_IN, 0.001e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), 0);
        assertEq(BORROW_TOKEN.balanceOf(address(position)), 0);
        assertApproxEqRel(position.totalAllocated(), AMOUNT_IN, 0.005e18);
        assertEq(address(position.asset()), address(DEPOSIT_TOKEN));
        assertEq(position.pendingFees(), 0);
    }

    function test_close() public virtual {
        // given
        uint256 _borrowAmount = oracle.quote(
            address(DEPOSIT_TOKEN),
            address(BORROW_TOKEN),
            (AMOUNT_IN * 20_00) / MAX_BPS
        );

        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open(AMOUNT_IN, _borrowAmount);

        // when
        _close();

        // then
        assertApproxEqRel(DEPOSIT_TOKEN.balanceOf(address(position)), AMOUNT_IN, 0.01e18);
        assertEq(BORROW_TOKEN.balanceOf(address(position)), 0);
        assertFalse(position.isOpen());
        assertEq(position.totalAllocated(), 0);
        assertEq(position.pendingFees(), 0);
        (uint256 _latestTotalAllocated, uint256 _latestTimestamp) = position.latest();
        assertEq(_latestTotalAllocated, 0);
        assertEq(position.totalShares(), 0);
        assertEq(position.strategyId(), STRATEGY_ID);
        assertEq(address(position.positionRegistry()), positionRegistry);
        assertEq(position.ltv(), 0);
        assertEq(position.borrowedAmount(), 0);
        assertEq(position.depositedAmount(), 0);
        assertEq(uint256(position.status()), uint256(IStrategy.Status.CLOSED));
    }

    function test_push() public virtual {
        // given
        uint256 _borrowAmount = oracle.quote(
            address(DEPOSIT_TOKEN),
            address(BORROW_TOKEN),
            (AMOUNT_IN * 20_00) / MAX_BPS
        );

        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open(AMOUNT_IN, _borrowAmount);

        // when
        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _push(AMOUNT_IN, _borrowAmount);

        // then

        uint256 _expectedLTV = 0.2e18;

        assertApproxEqAbs(position.ltv(), _expectedLTV, 0.005e18);
        assertApproxEqRel(position.borrowedAmount(), _borrowAmount * 2, 0.01e18);
        assertApproxEqRel(position.depositedAmount(), 2 * AMOUNT_IN, 0.005e18);
        assertApproxEqRel(position.totalAllocated(), 2 * AMOUNT_IN, 0.01e18);
        assertApproxEqRel(position.totalShares(), position.totalAllocated(), 0.01e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), 0);
        assertEq(BORROW_TOKEN.balanceOf(address(position)), 0);
    }

    function test_pull() public virtual {
        // given
        uint256 _borrowAmount = oracle.quote(
            address(DEPOSIT_TOKEN),
            address(BORROW_TOKEN),
            (AMOUNT_IN * 20_00) / MAX_BPS
        );

        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open(AMOUNT_IN, _borrowAmount);

        // when
        _pull({vPoolShares_: type(uint256).max, withdrawAmount_: AMOUNT_IN / 2});

        // then
        assertApproxEqRel(position.borrowedAmount(), 0, 0.015e18);
        assertApproxEqAbs(position.ltv(), 0, 0.005e18);
        assertApproxEqRel(position.totalAllocated(), AMOUNT_IN / 2, 0.015e18);
        assertApproxEqRel(position.totalShares(), position.totalAllocated(), 0.015e18);
        assertApproxEqRel(BORROW_TOKEN.balanceOf(address(position)), 0, 0.001e18);
        assertApproxEqRel(DEPOSIT_TOKEN.balanceOf(address(position)), AMOUNT_IN / 2, 0.001e18);
    }

    function test_deposit() public {
        // given
        uint256 _borrowAmount = oracle.quote(
            address(DEPOSIT_TOKEN),
            address(BORROW_TOKEN),
            (AMOUNT_IN * 20_00) / MAX_BPS
        );

        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open(AMOUNT_IN, _borrowAmount);

        // when
        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _deposit(AMOUNT_IN);

        // then
        assertApproxEqAbs(position.ltv(), 0.1e18, 0.005e18);
        assertApproxEqRel(position.depositedAmount(), 2 * AMOUNT_IN, 0.005e18);
        assertApproxEqRel(position.totalAllocated(), 2 * AMOUNT_IN, 0.005e18);
        assertApproxEqRel(position.totalShares(), position.totalAllocated(), 0.01e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), 0);
        assertEq(BORROW_TOKEN.balanceOf(address(position)), 0);
    }

    function test_withdraw() public {
        // given
        uint256 _borrowAmount = oracle.quote(
            address(DEPOSIT_TOKEN),
            address(BORROW_TOKEN),
            (AMOUNT_IN * 20_00) / MAX_BPS
        );

        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open(AMOUNT_IN, _borrowAmount);

        // when
        uint256 _withdrawAmount = AMOUNT_IN / 2;
        _withdraw(_withdrawAmount);

        // then

        assertApproxEqAbs(position.ltv(), 0.4e18, 0.005e18);
        assertApproxEqRel(position.depositedAmount(), AMOUNT_IN / 2, 0.005e18);
        assertApproxEqRel(position.totalAllocated(), AMOUNT_IN / 2, 0.005e18);
        assertApproxEqRel(position.totalShares(), position.totalAllocated(), 0.01e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), _withdrawAmount);
        assertEq(BORROW_TOKEN.balanceOf(address(position)), 0);
    }

    function test_borrow() public {
        // given
        uint256 _borrowAmountInAssets = (AMOUNT_IN * 10_00) / MAX_BPS;
        uint256 _borrowAmount = oracle.quote(address(DEPOSIT_TOKEN), address(BORROW_TOKEN), _borrowAmountInAssets);

        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open(AMOUNT_IN, _borrowAmount);

        // when
        _borrow(_borrowAmount);

        // then
        assertApproxEqAbs(position.ltv(), 0.2e18, 0.005e18);
        assertApproxEqRel(position.totalAllocated(), AMOUNT_IN - _borrowAmountInAssets, 0.005e18);
        assertApproxEqRel(position.totalShares(), position.totalAllocated(), 0.01e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), 0);
        assertApproxEqRel(BORROW_TOKEN.balanceOf(address(position)), _borrowAmount, 0.001e18);
    }

    function test_repay() public {
        // given
        uint256 _borrowAmountInAssets = (AMOUNT_IN * 20_00) / MAX_BPS;
        uint256 _borrowAmount = oracle.quote(address(DEPOSIT_TOKEN), address(BORROW_TOKEN), _borrowAmountInAssets);

        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open(AMOUNT_IN, _borrowAmount);

        // when
        uint256 _repayAmount = _borrowAmount / 2;
        deal(address(BORROW_TOKEN), address(position), _repayAmount);
        _repay(_repayAmount);

        // then
        assertApproxEqAbs(position.ltv(), 0.1e18, 0.005e18);
        assertApproxEqRel(position.totalAllocated(), AMOUNT_IN + _borrowAmountInAssets / 2, 0.005e18);
        assertApproxEqRel(position.totalShares(), position.totalAllocated(), 0.01e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), 0);
        assertEq(BORROW_TOKEN.balanceOf(address(position)), 0);
    }

    function test_repayAndWithdraw() public {
        // given
        uint256 _borrowAmountInAssets = (AMOUNT_IN * 20_00) / MAX_BPS;
        uint256 _borrowAmount = oracle.quote(address(DEPOSIT_TOKEN), address(BORROW_TOKEN), _borrowAmountInAssets);

        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open(AMOUNT_IN, _borrowAmount);

        // when
        uint256 _repayAmount = _borrowAmount / 2;
        uint256 _repayAmountInAssets = _borrowAmountInAssets / 2;
        uint256 _withdrawAmount = AMOUNT_IN / 10;
        deal(address(BORROW_TOKEN), address(position), _repayAmount);
        _repayAndWithdraw(_repayAmount, _withdrawAmount);

        // then
        assertApproxEqAbs(position.ltv(), 0.11e18, 0.005e18);
        assertApproxEqRel(position.totalAllocated(), AMOUNT_IN + _repayAmountInAssets - _withdrawAmount, 0.005e18);
        assertApproxEqRel(position.totalShares(), position.totalAllocated(), 0.01e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), _withdrawAmount);
        assertApproxEqRel(BORROW_TOKEN.balanceOf(address(position)), 0, 0.001e18);
    }

    function test_depositAndBorrow() public {
        // given
        uint256 _borrowAmountInAssets = (AMOUNT_IN * 10_00) / MAX_BPS;
        uint256 _borrowAmount = oracle.quote(address(DEPOSIT_TOKEN), address(BORROW_TOKEN), _borrowAmountInAssets);

        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open(AMOUNT_IN, _borrowAmount);

        // when
        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _depositAndBorrow(AMOUNT_IN, _borrowAmount);

        // then
        assertApproxEqAbs(position.ltv(), 0.1e18, 0.005e18);
        assertApproxEqRel(position.totalAllocated(), 2 * AMOUNT_IN - _borrowAmountInAssets, 0.005e18);
        assertApproxEqRel(position.totalShares(), position.totalAllocated(), 0.01e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), 0);
        assertApproxEqRel(BORROW_TOKEN.balanceOf(address(position)), _borrowAmount, 0.001e18);
    }

    function test_depositToYield() public {
        // given
        uint256 _borrowAmount = oracle.quote(
            address(DEPOSIT_TOKEN),
            address(BORROW_TOKEN),
            (AMOUNT_IN * 20_00) / MAX_BPS
        );

        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open(AMOUNT_IN, _borrowAmount);
        _borrow(_borrowAmount);

        // when
        _depositToYield(_borrowAmount);

        // then
        assertApproxEqAbs(position.ltv(), 0.4e18, 0.005e18);
        assertApproxEqRel(position.depositedAmount(), AMOUNT_IN, 0.005e18);
        assertApproxEqRel(position.totalAllocated(), AMOUNT_IN, 0.005e18);
        assertApproxEqRel(position.totalShares(), position.totalAllocated(), 0.01e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), 0);
        assertEq(BORROW_TOKEN.balanceOf(address(position)), 0);
    }

    function test_withdrawFromYield() public {
        // given
        uint256 _borrowAmount = oracle.quote(
            address(DEPOSIT_TOKEN),
            address(BORROW_TOKEN),
            (AMOUNT_IN * 20_00) / MAX_BPS
        );
        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open(AMOUNT_IN, _borrowAmount);
        uint256 _borrowedBefore = position.borrowedAmount();

        // when
        _withdrawFromYield(type(uint256).max);

        // then
        assertApproxEqAbs(position.ltv(), 0.2e18, 0.005e18);
        assertApproxEqRel(position.depositedAmount(), AMOUNT_IN, 0.005e18);
        assertApproxEqRel(position.totalAllocated(), (AMOUNT_IN * 80_00) / MAX_BPS, 0.005e18);
        assertApproxEqRel(position.totalShares(), position.totalAllocated(), 0.01e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), 0);
        assertEq(BORROW_TOKEN.balanceOf(address(position)), _borrowedBefore);
    }

    function test_claim() public virtual {
        // given
        uint256 _borrowAmount = oracle.quote(
            address(DEPOSIT_TOKEN),
            address(BORROW_TOKEN),
            (AMOUNT_IN * 20_00) / MAX_BPS
        );
        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open(AMOUNT_IN, _borrowAmount);

        // when
        vm.warp(block.timestamp + 180 days);
        uint256 _allocatedBefore = position.totalAllocated();
        _claim();
        uint256 _allocatedAfter = position.totalAllocated();

        // then
        assertGt(_allocatedAfter, _allocatedBefore);
    }
}

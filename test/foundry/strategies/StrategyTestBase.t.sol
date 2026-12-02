// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IERC20, IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {PositionRegistry} from "src/PositionRegistry.sol";
import {ISwapper} from "src/interfaces/external/ISwapper.sol";
import {IMasterOracle} from "src/interfaces/external/IMasterOracle.sol";
import {IPositionRegistry} from "src/interfaces/IPositionRegistry.sol";
import {Strategy, IStrategy} from "src/strategies/Strategy.sol";
import {FlashLoanExecutor, FlashLoanERC7579Executor} from "src/executors/flash-loan/FlashLoanERC7579Executor.sol";
import {IERC7579Account} from "kernel/interfaces/IERC7579Account.sol";
import {ExecLib} from "kernel/utils/ExecLib.sol";
import {Execution} from "kernel/types/Structs.sol";
import {KernelHelper} from "../helpers/KernelHelper.sol";
import {Addresses} from "../helpers/Addresses.sol";
import {IBorrowStrategy} from "src/interfaces/IBorrowStrategy.sol";
import {SwapParams, SwapAggregator} from "src/components/SwapAggregator.sol";

abstract contract StrategyTestBase is Test {
    using Address for address;

    uint256 constant MAX_BPS = 100_00;

    uint256 constant STRATEGY_ID = 1;

    IERC20 DEPOSIT_TOKEN;
    IERC20 BORROW_TOKEN;
    IERC20 REWARD_TOKEN;
    uint256 AMOUNT_IN;
    uint256 LEVERAGE_X;

    IBorrowStrategy internal strategy;
    IBorrowStrategy internal position;

    IMasterOracle oracle;
    ISwapper swapper;
    SwapAggregator swapAggregator;

    FlashLoanExecutor executor;
    KernelHelper kernelHelper;

    address alice;
    uint256 alicePk;
    address smartAccount;
    address bob;

    address positionRegistry = address(0xB);
    address feeCollector = address(0xC);
    address feePolicy = address(0xD);
    address masterOracle = makeAddr("masterOracle");

    function setUp() public virtual {
        _forkSetUp();

        kernelHelper = new KernelHelper();
        (alice, alicePk) = makeAddrAndKey("alice");
        bob = makeAddr("bob");
        // Kernel factory has same address across all chains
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
        vm.mockCall(positionRegistry, abi.encodeWithSignature("feeCollector()"), abi.encode(feeCollector));
        vm.mockCall(positionRegistry, abi.encodeWithSignature("swapAggregator()"), abi.encode(swapAggregator));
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

        position = IBorrowStrategy(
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

    function _forkSetUp() internal virtual {
        vm.createSelectFork(vm.envString("FORK_NODE_URL"), vm.envUint("FORK_BLOCK_NUMBER"));
    }

    function _customSetUp() internal virtual {}

    function _getFlashLenders() internal virtual returns (FlashLoanExecutor.FlashLender[] memory);

    function _deployStrategyImpl() internal virtual;

    function _open(uint256 depositAmount_, uint256 borrowAmount_) internal virtual;

    function _close() internal virtual;

    function _push(uint256 depositAmount_, uint256 borrowAmount_) internal virtual;

    function _pull(uint256 repayAmount_, uint256 withdrawAmount_) internal virtual;

    function _open_leveraged(uint256 depositAmount_, uint256 leverageX_) internal virtual;

    function _close_leveraged() internal virtual;

    function _push_leveraged(uint256 depositAmount_, uint256 leverageX_) internal virtual;

    function _pull_leveraged(uint256 repayAmount_, uint256 withdrawAmount_) internal virtual;

    function _claim() internal virtual {}

    function _depositAndBorrow(uint256 depositAmount_, uint256 borrowAmount_) internal virtual;

    function _repayAndWithdraw(uint256 repayAmount_, uint256 withdrawAmount_) internal virtual;

    function _deposit(uint256 depositAmount_) internal virtual;

    function _withdraw(uint256 withdrawAmount_) internal virtual;

    function _borrow(uint256 borrowAmount_) internal virtual;

    function _repay(uint256 repayAmount_) internal virtual;

    function _assertsAfterOpening() internal view virtual {}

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
        _assertsAfterOpening();

        // then
        uint256 _expectedLTV = 0.2e18;

        assertTrue(position.isOpen());
        assertApproxEqAbs(position.ltv(), _expectedLTV, 0.005e18);
        assertApproxEqRel(position.borrowedAmount(), _borrowAmount, 0.001e18);
        assertApproxEqRel(position.depositedAmount(), AMOUNT_IN, 0.001e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), 0);
        assertEq(BORROW_TOKEN.balanceOf(address(position)), _borrowAmount);
        assertApproxEqRel(position.totalAllocated(), (AMOUNT_IN * 80_00) / MAX_BPS, 0.005e18);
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
        uint256 _debt = position.borrowedAmount();
        deal(address(BORROW_TOKEN), address(position), 2 * _debt);
        uint256 _borrowBalanceBefore = BORROW_TOKEN.balanceOf(address(position));
        vm.warp(block.timestamp + 1 hours);
        _close();

        // then
        assertApproxEqRel(DEPOSIT_TOKEN.balanceOf(address(position)), AMOUNT_IN, 0.01e18);
        assertLe(BORROW_TOKEN.balanceOf(address(position)), _borrowBalanceBefore, "Borrow token balance");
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

    /*//////////////////////////////////////////////////////////////
                             MASTER ORACLE
    //////////////////////////////////////////////////////////////*/

    /// @dev Only matches when the position queries the registry with its collateral and strategy id
    function _mockUsingMasterOracle(bool enabled_) internal {
        vm.mockCall(positionRegistry, abi.encodeWithSignature("masterOracle()"), abi.encode(masterOracle));
        vm.mockCall(
            positionRegistry,
            abi.encodeCall(IPositionRegistry.isUsingMasterOracle, (address(DEPOSIT_TOKEN), STRATEGY_ID)),
            abi.encode(enabled_)
        );
    }

    /// @dev Full calldata of the master oracle call that prices `debt_` (in borrow token) into the deposit token
    /// Note: Implementations must compute any USD leg independently of the lending component under test
    function _masterOracleDebtCalldata(uint256 debt_) internal view virtual returns (bytes memory);

    function _mockMasterOracleDebt(uint256 debt_, uint256 debtInAssets_) internal {
        vm.mockCall(masterOracle, _masterOracleDebtCalldata(debt_), abi.encode(debtInAssets_));
    }

    function _enableMasterOracle() internal {
        vm.etch(masterOracle, hex"00");
        _mockUsingMasterOracle(true);
    }

    function _openWithDebt() internal {
        uint256 _borrowAmount = oracle.quote(
            address(DEPOSIT_TOKEN),
            address(BORROW_TOKEN),
            (AMOUNT_IN * 20_00) / MAX_BPS
        );

        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open(AMOUNT_IN, _borrowAmount);
    }

    /// @dev The exact debt is only known after borrowing, so any master oracle call is matched while opening.
    /// Afterwards, only the expected calldata is mocked and any other call reverts.
    function _openUsingMasterOracle(uint256 debtInAssets_) internal {
        _enableMasterOracle();
        vm.mockCall(masterOracle, bytes(""), abi.encode(debtInAssets_));
        _openWithDebt();

        vm.mockCallRevert(masterOracle, bytes(""), "unexpected-master-oracle-call");
        _mockMasterOracleDebt(position.borrowedAmount(), debtInAssets_);
    }

    function test_totalAllocated_usingMasterOracle() public virtual {
        // given
        // Market pricing: debt worth 18% of the deposit (instead of 20% using the protocol's pricing)
        uint256 _marketDebtInAssets = (AMOUNT_IN * 18_00) / MAX_BPS;

        // when
        _openUsingMasterOracle(_marketDebtInAssets);

        // then
        assertEq(position.totalAllocated(), position.depositedAmount() - _marketDebtInAssets);
        (uint256 _latestTotalAllocated, ) = position.latest();
        assertEq(_latestTotalAllocated, position.totalAllocated());
        // Lending views keep using the protocol's oracle
        assertApproxEqAbs(position.ltv(), 0.2e18, 0.005e18);
    }

    function test_totalAllocated_masterOracleEnabledAfterOpen() public virtual {
        // given
        _openWithDebt();
        uint256 _allocatedBefore = position.totalAllocated();
        assertApproxEqRel(_allocatedBefore, (AMOUNT_IN * 80_00) / MAX_BPS, 0.005e18);

        // when
        uint256 _marketDebtInAssets = (AMOUNT_IN * 18_00) / MAX_BPS;
        _mockMasterOracleDebt(position.borrowedAmount(), _marketDebtInAssets);
        _enableMasterOracle();

        // then
        assertEq(position.totalAllocated(), position.depositedAmount() - _marketDebtInAssets);
    }

    function test_totalAllocated_masterOracleReverts() public virtual {
        // given
        _openUsingMasterOracle(0);

        // when
        vm.mockCallRevert(masterOracle, _masterOracleDebtCalldata(position.borrowedAmount()), "oracle-failure");

        // then
        vm.expectRevert("oracle-failure");
        position.totalAllocated();
    }

    function test_totalAllocated_masterOracleDisabled_usesProtocolOracle() public virtual {
        // given
        _openUsingMasterOracle(0);

        // when
        _mockUsingMasterOracle(false);

        // then
        assertApproxEqRel(position.totalAllocated(), (AMOUNT_IN * 80_00) / MAX_BPS, 0.005e18);
    }

    function test_totalAllocated_masterOracle_debtWorthMoreThanDeposit() public virtual {
        // given
        _openUsingMasterOracle(0);

        // when
        _mockMasterOracleDebt(position.borrowedAmount(), AMOUNT_IN * 2);

        // then
        assertEq(position.totalAllocated(), 0);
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
        assertApproxEqRel(position.depositedAmount(), AMOUNT_IN * 2, 0.005e18);
        assertApproxEqRel(position.totalAllocated(), (2 * (AMOUNT_IN * 80_00)) / MAX_BPS, 0.01e18);
        assertApproxEqRel(position.totalShares(), position.totalAllocated(), 0.01e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), 0);
        assertApproxEqRel(BORROW_TOKEN.balanceOf(address(position)), 2 * _borrowAmount, 0.001e18);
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
        _pull({repayAmount_: _borrowAmount / 2, withdrawAmount_: AMOUNT_IN / 2});

        // then
        uint256 _expectedLTV = 0.2e18;

        assertApproxEqRel(position.borrowedAmount(), _borrowAmount / 2, 0.015e18);
        assertApproxEqAbs(position.ltv(), _expectedLTV, 0.005e18);
        assertApproxEqRel(position.totalAllocated(), (AMOUNT_IN * 80_00) / MAX_BPS / 2, 0.015e18);
        assertApproxEqRel(position.totalShares(), position.totalAllocated(), 0.015e18);
        assertApproxEqRel(BORROW_TOKEN.balanceOf(address(position)), _borrowAmount / 2, 0.001e18);
        assertApproxEqRel(DEPOSIT_TOKEN.balanceOf(address(position)), AMOUNT_IN / 2, 0.001e18);
    }

    function test_open_leveraged() public virtual {
        // given
        assertFalse(position.isOpen());
        assertEq(position.totalAllocated(), 0);

        // when
        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open_leveraged(AMOUNT_IN, LEVERAGE_X);

        // then
        uint256 _expectedLTV = ((LEVERAGE_X - 1e18) * 1e18) / LEVERAGE_X;
        uint256 _expectedBorrowedAmount = oracle.quote(
            address(DEPOSIT_TOKEN),
            address(BORROW_TOKEN),
            (AMOUNT_IN * (LEVERAGE_X - 1e18)) / 1e18
        );

        assertApproxEqAbs(position.ltv(), _expectedLTV, 0.005e18);
        assertApproxEqRel(position.borrowedAmount(), _expectedBorrowedAmount, 0.01e18);
        assertApproxEqRel(position.depositedAmount(), (AMOUNT_IN * LEVERAGE_X) / 1e18, 0.0075e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), 0);
        assertApproxEqAbs(BORROW_TOKEN.balanceOf(address(position)), 0, 1);
        assertTrue(position.isOpen());
        assertApproxEqRel(position.totalAllocated(), AMOUNT_IN, 0.015e18);
        assertEq(address(position.asset()), address(DEPOSIT_TOKEN));
        assertEq(position.pendingFees(), 0);
    }

    function test_close_leveraged() public virtual {
        // given
        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open_leveraged(AMOUNT_IN, LEVERAGE_X);

        uint256 _borrowBefore = position.borrowedAmount();

        // when
        _close_leveraged();

        // then
        assertApproxEqRel(DEPOSIT_TOKEN.balanceOf(address(position)), AMOUNT_IN, 0.01e18);
        assertApproxEqAbs(BORROW_TOKEN.balanceOf(address(position)), 0, (0.005e18 * _borrowBefore) / 1e18);
        assertFalse(position.isOpen());
        assertEq(position.totalAllocated(), 0);
        // assertEq(address(position.asset()), address(0));
        assertEq(position.pendingFees(), 0);
        (uint256 _latestTotalAllocated, uint256 _latestTimestamp) = position.latest();
        assertEq(_latestTotalAllocated, 0);
        // assertEq(_latestTimestamp, 0);
        assertEq(position.totalShares(), 0);
        assertEq(position.strategyId(), STRATEGY_ID);
        assertEq(address(position.positionRegistry()), positionRegistry);
        assertEq(position.ltv(), 0);
        assertEq(position.borrowedAmount(), 0);
        assertEq(position.depositedAmount(), 0);
    }

    function test_push_leveraged() public virtual {
        // given
        uint256 openAmount = AMOUNT_IN;
        deal(address(DEPOSIT_TOKEN), address(position), openAmount);
        _open_leveraged(openAmount, LEVERAGE_X);

        // when
        uint256 _pushAmount = AMOUNT_IN / 2;
        deal(address(DEPOSIT_TOKEN), address(position), _pushAmount);
        _push_leveraged(_pushAmount, LEVERAGE_X);

        // then

        uint256 _expectedLTV = ((LEVERAGE_X - 1e18) * 1e18) / LEVERAGE_X;
        uint256 _expectedBorrowedAmount = oracle.quote(
            address(DEPOSIT_TOKEN),
            address(BORROW_TOKEN),
            ((openAmount + _pushAmount) * (LEVERAGE_X - 1e18)) / 1e18
        );

        assertApproxEqAbs(position.ltv(), _expectedLTV, 0.0075e18);
        assertApproxEqRel(position.borrowedAmount(), _expectedBorrowedAmount, 0.01e18);
        assertApproxEqRel(position.depositedAmount(), ((openAmount + _pushAmount) * LEVERAGE_X) / 1e18, 0.0075e18);
        assertApproxEqRel(position.totalAllocated(), openAmount + _pushAmount, 0.015e18);
        assertApproxEqRel(position.totalShares(), position.totalAllocated(), 0.01e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), 0);
        assertApproxEqAbs(BORROW_TOKEN.balanceOf(address(position)), 0, 5);
    }

    function test_pull_leveraged() public virtual {
        // given
        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open_leveraged(AMOUNT_IN, LEVERAGE_X);

        // when
        uint256 _amountOut = 0;
        _pull_leveraged({repayAmount_: UINT256_MAX, withdrawAmount_: _amountOut});

        // then
        assertEq(position.borrowedAmount(), 0);
        assertApproxEqAbs(position.ltv(), 0, 0.015e18);
        assertApproxEqRel(position.totalAllocated(), AMOUNT_IN, 0.015e18);
        assertApproxEqRel(position.totalShares(), AMOUNT_IN, 0.015e18);
        assertApproxEqAbs(
            BORROW_TOKEN.balanceOf(address(position)),
            0,
            10 ** IERC20Metadata(address(BORROW_TOKEN)).decimals()
        );
        assertLt(
            DEPOSIT_TOKEN.balanceOf(address(position)),
            5 * 10 ** IERC20Metadata(address(DEPOSIT_TOKEN)).decimals()
        );
    }

    function test_increase_x() external virtual {
        // given
        assertEq(LEVERAGE_X, 1.5e18);
        uint256 openAmount = AMOUNT_IN;
        deal(address(DEPOSIT_TOKEN), address(position), openAmount);
        _open_leveraged(openAmount, LEVERAGE_X);

        uint256 collateralBefore = position.depositedAmount();
        uint256 debtBefore = oracle.quote(address(BORROW_TOKEN), address(DEPOSIT_TOKEN), position.borrowedAmount());
        uint256 xBefore = (collateralBefore * 1e18) / (collateralBefore - debtBefore);
        assertApproxEqAbs(xBefore, 1.5e18, 0.01e18);

        // when
        uint256 newX = 1.75e18;
        uint256 leveragedAmount = ((newX * (collateralBefore - debtBefore)) / 1e18) - collateralBefore;

        (
            uint256 flashLoanAmount,
            uint256 borrowAmount,
            uint256 transferOutAmount
        ) = _calculatePushFeatureWithFlashLoanAndNoDeposit({
                flashToken_: DEPOSIT_TOKEN,
                depositToken_: DEPOSIT_TOKEN,
                borrowToken_: BORROW_TOKEN,
                leveragedAmount_: leveragedAmount
            });

        bytes memory _featureCalldata = abi.encodeCall(
            IBorrowStrategy.depositAndBorrow,
            (leveragedAmount, borrowAmount)
        );

        _callPushFeatureWithFlashLoan({
            flashLoanToken_: DEPOSIT_TOKEN,
            flashLoanAmount_: flashLoanAmount,
            depositToken_: DEPOSIT_TOKEN,
            featureCalldata_: _featureCalldata,
            transferOutToken_: BORROW_TOKEN,
            transferOutAmount_: transferOutAmount
        });

        // then
        uint256 collateralAfter = position.depositedAmount();
        uint256 debtAfter = oracle.quote(address(BORROW_TOKEN), address(DEPOSIT_TOKEN), position.borrowedAmount());
        uint256 xAfter = (collateralAfter * 1e18) / (collateralAfter - debtAfter);
        assertApproxEqAbs(xAfter, 1.75e18, 0.02e18);
    }

    function test_decrease_x() external virtual {
        // given
        assertEq(LEVERAGE_X, 1.5e18);
        uint256 openAmount = AMOUNT_IN;
        deal(address(DEPOSIT_TOKEN), address(position), openAmount);
        _open_leveraged(openAmount, LEVERAGE_X);

        uint256 collateralBefore = position.depositedAmount();
        uint256 debtBefore = oracle.quote(address(BORROW_TOKEN), address(DEPOSIT_TOKEN), position.borrowedAmount());
        uint256 xBefore = (collateralBefore * 1e18) / (collateralBefore - debtBefore);
        assertApproxEqAbs(xBefore, 1.5e18, 0.01e18);

        // when
        uint256 newX = 1.25e18;
        // Note: When decreasing X, the A value will be negative
        int256 A = (int256(((newX * (collateralBefore - debtBefore)) / 1e18)) - int256(collateralBefore));
        uint256 repayAmount = oracle.quote(address(DEPOSIT_TOKEN), address(BORROW_TOKEN), uint256(-A));

        (uint256 _flashLoanAmount, uint256 _transferOutAmount) = _calculatePullFeatureWithFlashLoan(
            BORROW_TOKEN,
            DEPOSIT_TOKEN,
            BORROW_TOKEN,
            repayAmount
        );

        bytes memory _featureCalldata = abi.encodeCall(
            IBorrowStrategy.repayAndWithdraw,
            (repayAmount, _transferOutAmount)
        );

        _callPullFeatureWithFlashLoan({
            flashLoanToken_: BORROW_TOKEN,
            flashLoanAmount_: _flashLoanAmount,
            positionBorrowToken_: BORROW_TOKEN,
            featureCalldata_: _featureCalldata,
            transferOutToken_: DEPOSIT_TOKEN,
            transferOutAmount_: _transferOutAmount
        });

        // then
        uint256 collateralAfter = position.depositedAmount();
        uint256 debtAfter = oracle.quote(address(BORROW_TOKEN), address(DEPOSIT_TOKEN), position.borrowedAmount());
        uint256 xAfter = (collateralAfter * 1e18) / (collateralAfter - debtAfter);
        assertApproxEqAbs(xAfter, 1.25e18, 0.01e18);
    }

    function test_deposit() public virtual {
        // given
        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open_leveraged(AMOUNT_IN, LEVERAGE_X);

        // when
        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _deposit(AMOUNT_IN);

        // then
        uint256 _expectedLTV = (AMOUNT_IN * (LEVERAGE_X - 1e18)) / (((AMOUNT_IN * LEVERAGE_X) / 1e18) + AMOUNT_IN);
        assertApproxEqAbs(position.ltv(), _expectedLTV, 0.005e18);
        assertApproxEqRel(position.depositedAmount(), ((AMOUNT_IN * LEVERAGE_X) / 1e18) + AMOUNT_IN, 0.005e18);
        assertApproxEqRel(position.totalAllocated(), (2 * AMOUNT_IN), 0.0075e18);
        assertApproxEqRel(position.totalShares(), position.totalAllocated(), 0.01e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), 0);
        assertApproxEqAbs(BORROW_TOKEN.balanceOf(address(position)), 0, 5);
    }

    function test_withdraw() public virtual {
        // given
        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open_leveraged(AMOUNT_IN, LEVERAGE_X);

        // when
        uint256 _withdrawAmount = AMOUNT_IN / 10;
        _withdraw(_withdrawAmount);

        // then
        uint256 _expectedLTV = (AMOUNT_IN * (LEVERAGE_X - 1e18)) /
            (((AMOUNT_IN * LEVERAGE_X) / 1e18) - _withdrawAmount);
        assertApproxEqAbs(position.ltv(), _expectedLTV, 0.005e18);
        assertApproxEqRel(position.depositedAmount(), ((AMOUNT_IN * LEVERAGE_X) / 1e18) - _withdrawAmount, 0.0075e18);
        assertApproxEqRel(position.totalAllocated(), AMOUNT_IN - _withdrawAmount, 0.015e18);
        assertApproxEqRel(position.totalShares(), position.totalAllocated(), 0.01e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), _withdrawAmount);
        assertApproxEqAbs(BORROW_TOKEN.balanceOf(address(position)), 0, 5);
    }

    function test_borrow() public virtual {
        // given
        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open_leveraged(AMOUNT_IN, LEVERAGE_X);

        // when
        uint256 _borrowAmountInAssets = AMOUNT_IN / 10;
        uint256 _borrowAmount = oracle.quote(address(DEPOSIT_TOKEN), address(BORROW_TOKEN), _borrowAmountInAssets);
        _borrow(_borrowAmount);

        // then
        uint256 _expectedLTV = ((((AMOUNT_IN * (LEVERAGE_X - 1e18)) / 1e18) + _borrowAmountInAssets) * 1e18) /
            position.depositedAmount();
        assertApproxEqAbs(position.ltv(), _expectedLTV, 0.01e18);
        assertApproxEqRel(position.totalAllocated(), AMOUNT_IN - _borrowAmountInAssets, 0.015e18);
        assertApproxEqRel(position.totalShares(), position.totalAllocated(), 0.01e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), 0);
        assertApproxEqRel(BORROW_TOKEN.balanceOf(address(position)), _borrowAmount, 0.001e18);
    }

    function test_repay() public virtual {
        // given
        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open_leveraged(AMOUNT_IN, LEVERAGE_X);

        // when
        uint256 _repayAmount = position.borrowedAmount() / 2;
        uint256 _repayAmountInAssets = oracle.quote(address(BORROW_TOKEN), address(DEPOSIT_TOKEN), _repayAmount);
        deal(address(BORROW_TOKEN), address(position), _repayAmount);
        _repay(_repayAmount);

        // then
        uint256 _expectedLTV = ((((AMOUNT_IN * (LEVERAGE_X - 1e18)) / 1e18) - _repayAmountInAssets) * 1e18) /
            position.depositedAmount();
        assertApproxEqAbs(position.ltv(), _expectedLTV, 0.005e18);
        assertApproxEqRel(position.totalAllocated(), AMOUNT_IN + _repayAmountInAssets, 0.01e18);
        assertApproxEqRel(position.totalShares(), position.totalAllocated(), 0.01e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), 0);
        assertApproxEqRel(BORROW_TOKEN.balanceOf(address(position)), 0, 0.001e18);
    }

    function test_repayAndWithdraw() public virtual {
        // given
        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open_leveraged(AMOUNT_IN, LEVERAGE_X);
        uint256 depositedAmountBefore = position.depositedAmount();

        // when
        uint256 _repayAmount = position.borrowedAmount() / 2;
        uint256 _repayAmountInAssets = oracle.quote(address(BORROW_TOKEN), address(DEPOSIT_TOKEN), _repayAmount);
        uint256 _withdrawAmount = AMOUNT_IN / 10;
        deal(address(BORROW_TOKEN), address(position), _repayAmount);
        _repayAndWithdraw(_repayAmount, _withdrawAmount);

        // then
        uint256 _expectedLTV = ((((AMOUNT_IN * (LEVERAGE_X - 1e18)) / 1e18) - _repayAmountInAssets) * 1e18) /
            (depositedAmountBefore - _withdrawAmount);
        assertApproxEqAbs(position.ltv(), _expectedLTV, 0.005e18);
        assertApproxEqRel(position.totalAllocated(), AMOUNT_IN + _repayAmountInAssets - _withdrawAmount, 0.01e18);
        assertApproxEqRel(position.totalShares(), position.totalAllocated(), 0.01e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), _withdrawAmount);
        assertApproxEqRel(BORROW_TOKEN.balanceOf(address(position)), 0, 0.001e18);
    }

    function test_depositAndBorrow() public virtual {
        // given
        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open_leveraged(AMOUNT_IN, LEVERAGE_X);

        // when
        uint256 _borrowAmountInAssets = AMOUNT_IN / 10;
        uint256 _borrowAmount = oracle.quote(address(DEPOSIT_TOKEN), address(BORROW_TOKEN), _borrowAmountInAssets);
        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _depositAndBorrow(AMOUNT_IN, _borrowAmount);

        // then
        uint256 _expectedLTV = ((((AMOUNT_IN * (LEVERAGE_X - 1e18)) / 1e18) + _borrowAmountInAssets) * 1e18) /
            (((AMOUNT_IN * LEVERAGE_X) / 1e18) + AMOUNT_IN);
        assertApproxEqAbs(position.ltv(), _expectedLTV, 0.005e18);
        assertApproxEqRel(position.totalAllocated(), 2 * AMOUNT_IN - _borrowAmountInAssets, 0.0075e18);
        assertApproxEqRel(position.totalShares(), position.totalAllocated(), 0.01e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), 0);
        assertApproxEqRel(BORROW_TOKEN.balanceOf(address(position)), _borrowAmount, 0.001e18);
    }

    /*//////////////////////////////////////////////////////////////
                           FLASH LOAN HELPERS
    //////////////////////////////////////////////////////////////*/

    function _callPushFeatureWithFlashLoan(
        IERC20 flashLoanToken_,
        uint256 flashLoanAmount_,
        IERC20 depositToken_,
        bytes memory featureCalldata_,
        IERC20 transferOutToken_,
        uint256 transferOutAmount_
    ) internal {
        Execution[] memory executions = new Execution[](2);
        executions[0] = Execution({target: address(position), value: 0, callData: featureCalldata_});
        executions[1] = Execution({
            target: address(position),
            value: 0,
            callData: abi.encodeWithSignature(
                "transferOut(address,address,uint256,(uint8,address,address,uint256,uint256,address,address,bytes))",
                transferOutToken_,
                address(executor),
                transferOutAmount_,
                (transferOutToken_ != flashLoanToken_)
                    ? SwapParams({
                        executorIndex: 0,
                        tokenIn: transferOutToken_,
                        tokenOut: flashLoanToken_,
                        amountIn: transferOutAmount_,
                        amountOutMin: 0,
                        receiver: address(executor),
                        refundAddress: address(executor),
                        callData: abi.encodeCall(
                            ISwapper.swapExactInput,
                            (
                                address(transferOutToken_),
                                address(flashLoanToken_),
                                transferOutAmount_,
                                0, // amountOutMin
                                address(executor)
                            )
                        )
                    })
                    : SwapParams({
                        executorIndex: 0,
                        tokenIn: IERC20(address(0)),
                        tokenOut: IERC20(address(0)),
                        amountIn: 0,
                        amountOutMin: 0,
                        receiver: address(0),
                        refundAddress: address(0),
                        callData: ""
                    })
            )
        });

        SwapParams memory _zapInParams = (flashLoanToken_ != depositToken_)
            ? SwapParams({
                executorIndex: 0,
                tokenIn: flashLoanToken_,
                tokenOut: depositToken_,
                amountIn: flashLoanAmount_,
                amountOutMin: 0,
                receiver: address(position),
                refundAddress: address(position),
                callData: abi.encodeCall(
                    ISwapper.swapExactInput,
                    (
                        address(flashLoanToken_),
                        address(depositToken_),
                        flashLoanAmount_,
                        0, // amountOutMin
                        address(position)
                    )
                )
            })
            : SwapParams({
                executorIndex: 0,
                tokenIn: IERC20(address(0)),
                tokenOut: IERC20(address(0)),
                amountIn: 0,
                amountOutMin: 0,
                receiver: address(0),
                refundAddress: address(0),
                callData: ""
            });

        vm.prank(alice);
        IERC7579Account(smartAccount).execute(
            ExecLib.encodeSimpleSingle(),
            ExecLib.encodeSingle(
                address(executor),
                0,
                abi.encodeCall(
                    FlashLoanExecutor.start,
                    (flashLoanToken_, flashLoanAmount_, address(position), _zapInParams, executions, alice)
                )
            )
        );
    }

    function _callPullFeatureWithFlashLoan(
        IERC20 flashLoanToken_,
        uint256 flashLoanAmount_,
        IERC20 positionBorrowToken_,
        bytes memory featureCalldata_,
        IERC20 transferOutToken_,
        uint256 transferOutAmount_
    ) internal {
        Execution[] memory executions = new Execution[](2);
        executions[0] = Execution({target: address(position), value: 0, callData: featureCalldata_});
        executions[1] = Execution({
            target: address(position),
            value: 0,
            callData: abi.encodeWithSignature(
                "transferOut(address,address,uint256,(uint8,address,address,uint256,uint256,address,address,bytes))",
                transferOutToken_,
                address(executor),
                transferOutAmount_,
                (transferOutToken_ != flashLoanToken_)
                    ? SwapParams({
                        executorIndex: 0,
                        tokenIn: transferOutToken_,
                        tokenOut: flashLoanToken_,
                        amountIn: transferOutAmount_,
                        amountOutMin: 0,
                        receiver: address(executor),
                        refundAddress: address(executor),
                        callData: abi.encodeCall(
                            ISwapper.swapExactInput,
                            (
                                address(transferOutToken_),
                                address(flashLoanToken_),
                                transferOutAmount_,
                                0, // amountOutMin
                                address(executor)
                            )
                        )
                    })
                    : SwapParams({
                        executorIndex: 0,
                        tokenIn: IERC20(address(0)),
                        tokenOut: IERC20(address(0)),
                        amountIn: 0,
                        amountOutMin: 0,
                        receiver: address(0),
                        refundAddress: address(0),
                        callData: ""
                    })
            )
        });

        SwapParams memory _zapInParams = (flashLoanToken_ != positionBorrowToken_)
            ? SwapParams({
                executorIndex: 0,
                tokenIn: flashLoanToken_,
                tokenOut: positionBorrowToken_,
                amountIn: flashLoanAmount_,
                amountOutMin: 0,
                receiver: address(position),
                refundAddress: address(position),
                callData: abi.encodeCall(
                    ISwapper.swapExactInput,
                    (
                        address(flashLoanToken_),
                        address(positionBorrowToken_),
                        flashLoanAmount_,
                        0, // amountOutMin
                        address(position)
                    )
                )
            })
            : SwapParams({
                executorIndex: 0,
                tokenIn: IERC20(address(0)),
                tokenOut: IERC20(address(0)),
                amountIn: 0,
                amountOutMin: 0,
                receiver: address(0),
                refundAddress: address(0),
                callData: ""
            });

        vm.prank(alice);
        IERC7579Account(smartAccount).execute(
            ExecLib.encodeSimpleSingle(),
            ExecLib.encodeSingle(
                address(executor),
                0,
                abi.encodeCall(
                    FlashLoanExecutor.start,
                    (
                        flashLoanToken_, // borrowToken
                        flashLoanAmount_, // borrowAmount
                        address(position),
                        _zapInParams,
                        executions,
                        alice
                    )
                )
            )
        );
    }

    function _calculatePushFeatureWithFlashLoan(
        IERC20 flashToken_,
        IERC20 depositToken_,
        IERC20 borrowToken_,
        uint256 amountIn_,
        uint256 leverageX_
    )
        internal
        view
        virtual
        returns (uint256 _flashLoanAmount, uint256 _depositAmount, uint256 _borrowAmount, uint256 _transferOutAmount)
    {
        uint256 _leveragedAmount = ((leverageX_ - 1e18) * amountIn_) / 1e18;

        _depositAmount = amountIn_ + _leveragedAmount;

        _flashLoanAmount = depositToken_ == flashToken_
            ? _leveragedAmount
            : oracle.quote(address(depositToken_), address(flashToken_), _leveragedAmount);

        uint256 _flashLoanRepayAmount = (executor.getRepayAmount(address(flashToken_), _flashLoanAmount) * 1.008e18) /
            1e18;

        _borrowAmount = oracle.quote(address(flashToken_), address(borrowToken_), _flashLoanRepayAmount);

        _transferOutAmount = _borrowAmount;
    }

    function _calculatePushFeatureWithFlashLoanAndNoDeposit(
        IERC20 flashToken_,
        IERC20 depositToken_,
        IERC20 borrowToken_,
        uint256 leveragedAmount_
    ) internal view virtual returns (uint256 _flashLoanAmount, uint256 _borrowAmount, uint256 _transferOutAmount) {
        _flashLoanAmount =
            (oracle.quote(address(depositToken_), address(flashToken_), leveragedAmount_) * 1.01e18) /
            1e18;

        uint256 _flashLoanRepayAmount = executor.getRepayAmount(address(flashToken_), _flashLoanAmount);

        _borrowAmount =
            (oracle.quote(address(flashToken_), address(borrowToken_), _flashLoanRepayAmount) * 1.025e18) /
            1e18;

        _transferOutAmount = _borrowAmount;
    }

    function _calculatePullFeatureWithFlashLoan(
        IERC20 flashToken_,
        IERC20 depositToken_,
        IERC20 borrowToken_,
        uint256 repayAmount_
    ) internal view virtual returns (uint256 _flashLoanAmount, uint256 _transferOutAmount) {
        _flashLoanAmount = oracle.quote(address(borrowToken_), address(flashToken_), repayAmount_) + 1; // zapIn
        uint256 _flashLoanRepayAmount = (executor.getRepayAmount(address(flashToken_), _flashLoanAmount) * 100_05) /
            MAX_BPS;
        _transferOutAmount = oracle.quote(address(flashToken_), address(depositToken_), _flashLoanRepayAmount); // zapOut
    }

    /*//////////////////////////////////////////////////////////////
                            EXECUTE FUNCTION TESTS
    //////////////////////////////////////////////////////////////*/

    function test_execute_WhitelistedCalldata_Success() public {
        // given
        address target = address(DEPOSIT_TOKEN);
        bytes memory calldata_ = abi.encodeWithSignature("transfer(address,uint256)", bob, 100e18);

        // Mock the whitelist check to return true
        vm.mockCall(
            positionRegistry,
            abi.encodeWithSignature("isCalldataWhitelisted(address,bytes)", target, calldata_),
            abi.encode(true)
        );

        // Fund the position with tokens
        deal(address(DEPOSIT_TOKEN), address(position), 100e18);

        uint256 balanceBefore = DEPOSIT_TOKEN.balanceOf(bob);

        // when
        vm.prank(Strategy(address(position)).owner());
        Strategy(address(position)).execute(target, 0, calldata_);

        // then
        assertEq(DEPOSIT_TOKEN.balanceOf(bob), balanceBefore + 100e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), 0);
    }

    function test_execute_NotWhitelistedCalldata_Revert() public {
        // given
        address target = address(DEPOSIT_TOKEN);
        bytes memory calldata_ = abi.encodeWithSignature("transfer(address,uint256)", bob, 100e18);

        // Mock the whitelist check to return false
        vm.mockCall(
            positionRegistry,
            abi.encodeWithSignature("isCalldataWhitelisted(address,bytes)", target, calldata_),
            abi.encode(false)
        );

        // Fund the position with tokens
        deal(address(DEPOSIT_TOKEN), address(position), 100e18);

        // when & then
        vm.prank(Strategy(address(position)).owner());
        vm.expectRevert(abi.encodeWithSelector(Strategy.CalldataNotWhitelisted.selector));
        Strategy(address(position)).execute(target, 0, calldata_);
    }

    function test_execute_OnlyOwner() public {
        // given
        address target = address(DEPOSIT_TOKEN);
        uint256 value = 0;
        bytes memory calldata_ = abi.encodeWithSignature("transfer(address,uint256)", bob, 100e18);

        // Mock the whitelist check to return true
        vm.mockCall(
            positionRegistry,
            abi.encodeWithSignature("isCalldataWhitelisted(address,uint256,bytes)", target, value, calldata_),
            abi.encode(true)
        );

        // Fund the position with tokens
        deal(address(DEPOSIT_TOKEN), address(position), 100e18);

        // when & then - Non-owner should not be able to call execute
        vm.prank(bob);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, bob));
        // Should revert due to access control
        Strategy(address(position)).execute(target, value, calldata_);
    }
}

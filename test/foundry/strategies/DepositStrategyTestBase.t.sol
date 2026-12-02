// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {Test} from "forge-std/Test.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {PositionRegistry} from "src/PositionRegistry.sol";
import {ISwapper} from "src/interfaces/external/ISwapper.sol";
import {IMasterOracle} from "src/interfaces/external/IMasterOracle.sol";
import {Strategy, IStrategy} from "src/strategies/Strategy.sol";
import {KernelHelper} from "../helpers/KernelHelper.sol";
import {Addresses} from "../helpers/Addresses.sol";
import {IStrategy} from "src/interfaces/IStrategy.sol";
import {SwapParams, SwapAggregator} from "src/components/SwapAggregator.sol";
import {MasterOracleMock} from "src/mock/MasterOracleMock.sol";

abstract contract DepositStrategyTestBase is Test {
    using Address for address;

    uint256 constant MAX_BPS = 100_00;

    uint256 constant STRATEGY_ID = 1;

    IERC20 DEPOSIT_TOKEN;
    IERC20 REWARD_TOKEN;
    uint256 AMOUNT_IN;

    IStrategy internal strategy;
    IStrategy internal position;

    IMasterOracle oracle;
    ISwapper swapper;
    SwapAggregator swapAggregator;

    KernelHelper kernelHelper;

    address alice;
    uint256 alicePk;
    address smartAccount;

    address positionRegistry = address(0xB);
    address feeCollector = address(0xC);
    address feePolicy = address(0xD);

    function setUp() public virtual {
        _forkSetUp();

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

        // Fee Policy
        vm.mockCall(feePolicy, abi.encodeWithSignature("quoteAllocatedInFee(uint256)"), abi.encode(0));
        vm.mockCall(feePolicy, abi.encodeWithSignature("quoteAllocatedOutFee(uint256)"), abi.encode(0));
        vm.mockCall(feePolicy, abi.encodeWithSignature("quoteTimeBasedFee()"), abi.encode(0));

        _deployStrategyImpl();

        position = IStrategy(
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

    function _deployStrategyImpl() internal virtual;

    function _open(uint256 depositAmount_) internal virtual;

    function _close() internal virtual;

    function _push(uint256 depositAmount_) internal virtual;

    function _pull(uint256 withdrawAmount_) internal virtual;

    function _claim() internal virtual {}

    /*//////////////////////////////////////////////////////////////
                                FEATURES
    //////////////////////////////////////////////////////////////*/

    function test_open() public virtual {
        // given
        assertFalse(position.isOpen());
        assertEq(position.totalAllocated(), 0);

        // when

        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open(AMOUNT_IN);

        // then
        assertTrue(position.isOpen());
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), 0);
        assertApproxEqRel(position.totalAllocated(), AMOUNT_IN, 0.00000005e18);
        assertEq(address(position.asset()), address(DEPOSIT_TOKEN));
        assertEq(position.pendingFees(), 0);
    }

    function test_close() public virtual {
        // given

        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open(AMOUNT_IN);

        // when
        _close();

        // then
        assertApproxEqRel(DEPOSIT_TOKEN.balanceOf(address(position)), AMOUNT_IN, 0.01e18);
        assertFalse(position.isOpen());
        assertEq(position.totalAllocated(), 0);
        assertEq(position.pendingFees(), 0);
        (uint256 _latestTotalAllocated, uint256 _latestTimestamp) = position.latest();
        assertEq(_latestTotalAllocated, 0);
        assertEq(position.totalShares(), 0);
        assertEq(position.strategyId(), STRATEGY_ID);
        assertEq(address(position.positionRegistry()), positionRegistry);
        assertEq(uint256(position.status()), uint256(IStrategy.Status.CLOSED));
    }

    function test_push() public virtual {
        // given

        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open(AMOUNT_IN);

        // when
        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _push(AMOUNT_IN);

        // then

        assertApproxEqRel(position.totalAllocated(), 2 * AMOUNT_IN, 0.00000005e18);
        assertApproxEqRel(position.totalShares(), position.totalAllocated(), 0.01e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), 0);
    }

    function test_pull() public virtual {
        // given

        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open(AMOUNT_IN);

        // when
        _pull(AMOUNT_IN / 2);

        // then
        assertApproxEqRel(position.totalAllocated(), AMOUNT_IN / 2, 0.00000005e18);
        assertApproxEqRel(position.totalShares(), position.totalAllocated(), 0.015e18);
        assertApproxEqRel(DEPOSIT_TOKEN.balanceOf(address(position)), AMOUNT_IN / 2, 0.001e18);
    }

    function test_claim() public virtual {
        // given

        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open(AMOUNT_IN);

        // when
        uint256 _rewardAmount = 1e18;

        deal(address(REWARD_TOKEN), address(position), _rewardAmount);
        SwapParams[] memory _swapParams = new SwapParams[](1);
        _swapParams[0] = SwapParams({
            executorIndex: 0,
            tokenIn: REWARD_TOKEN,
            tokenOut: position.asset(),
            amountIn: _rewardAmount,
            amountOutMin: 0,
            receiver: address(position),
            refundAddress: address(position),
            callData: abi.encodeCall(
                ISwapper.swapExactInput,
                (address(REWARD_TOKEN), address(position.asset()), _rewardAmount, 0, address(position))
            )
        });

        IERC20[] memory tokens = new IERC20[](1);
        uint256[] memory amounts = new uint256[](1);

        tokens[0] = REWARD_TOKEN;
        amounts[0] = _rewardAmount;

        bytes memory encodedData = abi.encode(tokens, amounts);
        vm.startPrank(smartAccount);
        position.claim(encodedData);
        position.swapAndAllocate(_swapParams);
        vm.stopPrank();

        // then
        uint256 _claimedInAssets = MasterOracleMock(address(oracle)).quote(
            address(REWARD_TOKEN),
            address(DEPOSIT_TOKEN),
            _rewardAmount
        );
        assertApproxEqRel(position.totalAllocated(), AMOUNT_IN + _claimedInAssets, 0.00000005e18);
    }
}

// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {PositionRegistry} from "src/PositionRegistry.sol";
import {MasterOracleMock} from "src/mock/MasterOracleMock.sol";
import {SwapperMock} from "src/mock/SwapperMock.sol";
import {ERC20Mock} from "src/mock/ERC20Mock.sol";
import {ERC4626ProtocolMock} from "src/mock/ERC4626ProtocolMock.sol";
import {ERC4626StrategyMock} from "src/mock/ERC4626StrategyMock.sol";
import {SimplestStrategyMock} from "src/mock/SimplestStrategyMock.sol";
import {Strategy, IStrategy} from "src/strategies/Strategy.sol";
import {Constants} from "../helpers/Constants.sol";
import {SwapParams, SwapAggregator} from "src/components/SwapAggregator.sol";

contract StrategyFuzz_Test is Test {
    using Address for address;

    // Note: Avoid underflow/overflow
    uint256 constant MAX_AMOUNT = type(uint96).max;

    uint256 constant STRATEGY_ID = 1;

    ERC20Mock ASSET;
    ERC20Mock REWARD_TOKEN;
    ERC20Mock OTHER_TOKEN;

    ERC4626ProtocolMock protocol;
    ERC4626StrategyMock strategy;
    ERC4626StrategyMock position;

    MasterOracleMock oracle;
    SwapperMock swapper;

    address alice = address(0xA);
    address positionRegistry = address(0xB);
    address feeCollector = address(0xC);
    address feePolicy = address(0xD);
    SwapAggregator swapAggregator;

    function setUp() public {
        ASSET = new ERC20Mock();
        REWARD_TOKEN = new ERC20Mock();
        OTHER_TOKEN = new ERC20Mock();

        oracle = new MasterOracleMock();
        swapper = new SwapperMock(oracle);
        swapAggregator = new SwapAggregator(address(swapper), address(0), address(0), address(0), address(0));

        protocol = new ERC4626ProtocolMock(ASSET, REWARD_TOKEN);
        strategy = new ERC4626StrategyMock();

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

        // MasterOracle
        oracle.updatePrice(address(ASSET), 1e18);
        oracle.updatePrice(address(REWARD_TOKEN), 10e18);

        // Account setup
        deal(address(ASSET), alice, 1_000_000e18);
        deal(address(ASSET), address(swapper), MAX_AMOUNT);
        deal(address(REWARD_TOKEN), address(swapper), MAX_AMOUNT);

        // Initialize position
        position = ERC4626StrategyMock(
            address(
                new ERC1967Proxy{salt: bytes32(0)}(
                    address(strategy),
                    abi.encodeWithSignature("initialize(uint256,address,address)", STRATEGY_ID, alice, positionRegistry)
                )
            )
        );
    }

    function _open(uint256 amountIn_) private {
        bytes memory _positionParams = abi.encode(abi.encode(address(ASSET)), abi.encode(protocol));
        bytes memory _pushParams = abi.encode(amountIn_);
        deal(address(ASSET), alice, amountIn_);
        vm.startPrank(alice);
        ASSET.transfer((address(position)), amountIn_);
        position.open(_positionParams, _pushParams);
        vm.stopPrank();
    }

    function _close(uint256 amountOut_) private {
        bytes memory _pullParams = abi.encode(amountOut_);
        vm.prank(alice);
        position.close({claimParams_: abi.encode(new SwapParams[](1), ""), pullParams_: _pullParams});
    }

    function _push(uint256 amountIn_) private {
        deal(address(ASSET), alice, amountIn_);
        vm.startPrank(alice);
        ASSET.transfer((address(position)), amountIn_);
        position.push(abi.encode(amountIn_));
        vm.stopPrank();
    }

    function _pull(uint256 amountOut_) private {
        vm.prank(alice);
        position.pull(abi.encode(amountOut_));
    }

    function _claim(uint256 rewardsInAsset_) private {
        uint256 _claimable = oracle.quote(address(ASSET), address(REWARD_TOKEN), rewardsInAsset_);
        REWARD_TOKEN.mint(address(protocol), _claimable);
        protocol.updateClaimable(address(position), _claimable);

        SwapParams[] memory _swapParams = new SwapParams[](1);
        _swapParams[0] = SwapParams({
            executorIndex: 0,
            tokenIn: REWARD_TOKEN,
            tokenOut: ASSET,
            amountIn: _claimable,
            receiver: address(position),
            callData: abi.encodeWithSelector(
                SwapperMock.swapExactInput.selector,
                REWARD_TOKEN,
                ASSET,
                _claimable,
                0, // amountOutMin
                position
            )
        });

        vm.prank(alice);
        position.claim(abi.encode(_swapParams, ""));
    }

    /*//////////////////////////////////////////////////////////////
                           SHARES CALCULATION
    //////////////////////////////////////////////////////////////*/

    // operation: 0 = deposit | 1 = profit | 2 = loss | 3 = withdraw
    function testDifferential_sharesCalculation(uint32[10] memory amounts_, uint8[10] memory operations_) public {
        vm.assume(operations_[0] == 0);

        ERC4626ProtocolMock erc4626 = new ERC4626ProtocolMock(ASSET, REWARD_TOKEN);
        SimplestStrategyMock simple = new SimplestStrategyMock();
        vm.store(address(simple), Constants.INITIALIZABLE_STORAGE, bytes32(uint256(0)));
        simple.initialize(STRATEGY_ID, address(this), positionRegistry);

        uint256 _len = amounts_.length;
        for (uint i; i < _len; ++i) {
            uint256 _amount = amounts_[i];
            uint256 _op = bound(operations_[i], 0, 3);

            if (_op == 0) {
                ASSET.mint(address(this), _amount);
                ASSET.approve(address(erc4626), _amount);
                erc4626.deposit(_amount, address(this));

                ASSET.mint(address(simple), _amount);
                if (i == 0) {
                    simple.open({positionParams_: abi.encode(abi.encode(ASSET)), pushParams_: abi.encode(_amount)});
                } else {
                    simple.push({params_: abi.encode(_amount)});
                }
            } else if (_op == 1) {
                deal(address(ASSET), address(erc4626), ASSET.balanceOf(address(erc4626)) + _amount);

                vm.store(address(simple), 0, bytes32(uint256(vm.load(address(simple), bytes32(0))) + _amount));
                deal(address(ASSET), address(simple), ASSET.balanceOf(address(simple)) + _amount);
            } else if (_op == 2) {
                uint256 _loss = Math.min(_amount, erc4626.totalAssets());
                deal(address(ASSET), address(erc4626), ASSET.balanceOf(address(erc4626)) - _loss);

                deal(address(ASSET), address(simple), ASSET.balanceOf(address(simple)) - _loss);
                vm.store(address(simple), 0, bytes32(uint256(vm.load(address(simple), bytes32(0))) - _loss));
            } else {
                _amount = Math.min(_amount, erc4626.maxWithdraw(address(this)));
                erc4626.withdraw(_amount, address(this), address(this));

                simple.pull({params_: abi.encode(_amount)});
            }

            assertEq(erc4626.totalSupply(), simple.totalShares());
        }
    }

    /*//////////////////////////////////////////////////////////////
                                  OPEN
    //////////////////////////////////////////////////////////////*/

    function testFuzz_open(uint128 amountIn_, uint128 fee_) public {
        // when
        if (amountIn_ == 0) {
            vm.mockCall(feePolicy, abi.encodeWithSignature("quoteTimeBasedFee()"), abi.encode(fee_));
        } else {
            vm.mockCall(feePolicy, abi.encodeWithSignature("quoteAllocatedInFee(uint256)"), abi.encode(fee_));
        }
        _open(amountIn_);

        // then
        assertEq(position.totalAllocated(), amountIn_);
        assertEq(position.pendingFees(), fee_);
        (uint256 _latestTotalAllocated, ) = position.latest();
        assertEq(_latestTotalAllocated, amountIn_);
        assertEq(position.totalShares(), amountIn_);
        assertEq(position.pricePerShare(), 1e18);
    }

    /*//////////////////////////////////////////////////////////////
                                 CLOSE
    //////////////////////////////////////////////////////////////*/

    function testFuzz_close(uint256 amount_, uint256 inFee_, uint256 outFee_) public {
        vm.assume(amount_ < MAX_AMOUNT);
        vm.assume(inFee_ < MAX_AMOUNT);
        vm.assume(outFee_ < MAX_AMOUNT);
        uint256 _fees = inFee_ + outFee_;

        // given
        vm.mockCall(feePolicy, abi.encodeWithSignature("quoteAllocatedInFee(uint256)"), abi.encode(inFee_));
        _open(amount_);

        // when
        vm.mockCall(feePolicy, abi.encodeWithSignature("quoteAllocatedOutFee(uint256)"), abi.encode(outFee_));
        _close(amount_);

        // then
        if (amount_ >= _fees) {
            assertEq(ASSET.balanceOf(address(position)), amount_ - _fees);
            assertEq(ASSET.balanceOf(address(feeCollector)), _fees);
        } else {
            assertEq(ASSET.balanceOf(address(position)), 0);
            assertEq(ASSET.balanceOf(address(feeCollector)), amount_);
        }
        assertEq(position.totalAllocated(), 0);
        assertEq(uint256(position.status()), uint256(IStrategy.Status.CLOSED));
        (uint256 _latestTotalAllocated, ) = position.latest();
        assertEq(_latestTotalAllocated, 0);
        assertEq(position.totalShares(), 0);
    }

    /*//////////////////////////////////////////////////////////////
                                 CLAIM
    //////////////////////////////////////////////////////////////*/

    function testFuzz_claim(uint256 allocated_, uint256 fee_, uint256 rewardsInAsset_) public {
        vm.assume(allocated_ < MAX_AMOUNT);
        vm.assume(fee_ < MAX_AMOUNT);
        vm.assume(rewardsInAsset_ < MAX_AMOUNT);
        vm.assume(allocated_ > 0);
        vm.assume(rewardsInAsset_ > 1e3); // ensures `swap amount out > 0`

        // given
        _open(allocated_);
        uint256 priceBefore = position.pricePerShare();

        // when
        vm.mockCall(feePolicy, abi.encodeWithSignature("quoteTimeBasedFee()"), abi.encode(fee_));
        _claim(rewardsInAsset_);

        // then
        assertApproxEqAbs(position.totalAllocated(), allocated_ + rewardsInAsset_, 1e3);
        assertEq(position.pendingFees(), fee_);
        assertGe(position.pricePerShare(), priceBefore);
    }

    /*//////////////////////////////////////////////////////////////
                           SWAP AND ALLOCATE
    //////////////////////////////////////////////////////////////*/

    function testFuzz_swapAndAllocate(uint256 amountIn_) public {
        vm.assume(amountIn_ >= 1e18 && amountIn_ < 1_000_000e18);

        // given
        uint256 _allocated = 1000e18;
        _open(_allocated);
        uint256 priceBefore = position.pricePerShare();

        // when
        uint256 _expectedAmountOut = oracle.quote(address(REWARD_TOKEN), address(ASSET), amountIn_);
        REWARD_TOKEN.mint(address(position), amountIn_);

        SwapParams[] memory _swapParams = new SwapParams[](1);
        _swapParams[0] = SwapParams({
            executorIndex: 0,
            tokenIn: REWARD_TOKEN,
            tokenOut: ASSET,
            amountIn: amountIn_,
            receiver: address(position),
            callData: abi.encodeWithSelector(
                SwapperMock.swapExactInput.selector,
                REWARD_TOKEN,
                ASSET,
                amountIn_,
                0, // amountOutMin
                position
            )
        });

        vm.prank(alice);
        position.swapAndAllocate(_swapParams, "");

        // then
        assertApproxEqAbs(position.totalAllocated(), _allocated + _expectedAmountOut, 0);
        assertEq(position.pricePerShare(), priceBefore);
    }

    /*//////////////////////////////////////////////////////////////
                                  PUSH
    //////////////////////////////////////////////////////////////*/

    function testFuzz_push(uint256 openAmount_, uint256 pushAmount_, uint256 fee_) public {
        vm.assume(openAmount_ < MAX_AMOUNT);
        vm.assume(pushAmount_ < MAX_AMOUNT);
        vm.assume(fee_ < MAX_AMOUNT);
        _open(openAmount_);

        // when
        if (pushAmount_ == 0) {
            vm.mockCall(feePolicy, abi.encodeWithSignature("quoteTimeBasedFee()"), abi.encode(fee_));
        } else {
            vm.mockCall(feePolicy, abi.encodeWithSignature("quoteAllocatedInFee(uint256)"), abi.encode(fee_));
        }
        _push(pushAmount_);

        // then
        assertEq(position.totalAllocated(), openAmount_ + pushAmount_);
        assertEq(position.pendingFees(), fee_);
        (uint256 _latestTotalAllocated, ) = position.latest();
        assertEq(_latestTotalAllocated, position.totalAllocated());
        assertEq(position.totalShares(), position.totalAllocated());
        assertEq(position.pricePerShare(), 1e18);
    }

    /*//////////////////////////////////////////////////////////////
                                  PULL
    //////////////////////////////////////////////////////////////*/

    function testFuzz_pull(uint256 openAmount_, uint256 pullAmount_, uint256 fee_) public {
        vm.assume(openAmount_ < MAX_AMOUNT);
        vm.assume(pullAmount_ < MAX_AMOUNT);
        vm.assume(fee_ < MAX_AMOUNT);
        vm.assume(pullAmount_ <= openAmount_);

        // given
        _open(openAmount_);

        // when
        if (pullAmount_ == 0) {
            vm.mockCall(feePolicy, abi.encodeWithSignature("quoteTimeBasedFee()"), abi.encode(fee_));
        } else {
            vm.mockCall(feePolicy, abi.encodeWithSignature("quoteAllocatedOutFee(uint256)"), abi.encode(fee_));
        }

        _pull(pullAmount_);

        // then
        assertEq(position.totalAllocated(), openAmount_ - pullAmount_);
        assertEq(position.totalShares(), openAmount_ - pullAmount_);
    }

    /*//////////////////////////////////////////////////////////////
                              TRANSFER OUT
    //////////////////////////////////////////////////////////////*/

    function testFuzz_givenAsset_transferOut(
        uint256 openAmount_,
        uint256 amountOut_,
        uint256 inFee_,
        bool isOpen_
    ) public {
        vm.assume(openAmount_ > 0 && openAmount_ < MAX_AMOUNT);
        vm.assume(amountOut_ > 0 && amountOut_ < MAX_AMOUNT);
        vm.assume(inFee_ < openAmount_ && inFee_ < MAX_AMOUNT);

        ERC20Mock _tokenOut = ASSET;

        // given
        vm.mockCall(feePolicy, abi.encodeWithSignature("quoteAllocatedInFee(uint256)"), abi.encode(inFee_));
        _open(openAmount_);
        if (!isOpen_) _close(openAmount_);
        _tokenOut.mint(address(position), amountOut_);
        uint256 _allocated = position.totalAllocated();
        uint256 _fee = position.pendingFees();
        uint256 _balanceBefore = _tokenOut.balanceOf(address(position));
        uint256 _expectedBalance = (_allocated >= _fee) ? 0 : Math.min(_balanceBefore, _fee - _allocated);

        // when
        vm.startPrank(alice);
        position.transferOut(_tokenOut, type(uint256).max);
        vm.expectRevert(Strategy.AmountGreaterThanMax.selector);
        position.transferOut(_tokenOut, 1);
        vm.stopPrank();

        // then
        uint256 _balanceAfter = _tokenOut.balanceOf(address(position));
        if (!isOpen_) {
            assertEq(_balanceAfter, 0);
        } else {
            assertEq(_balanceAfter, _expectedBalance);
        }
    }

    function testFuzz_givenNotAsset_transferOut(
        uint256 openAmount_,
        uint256 amountOut_,
        uint256 inFee_,
        bool isOpen_
    ) public {
        vm.assume(openAmount_ < MAX_AMOUNT);
        vm.assume(amountOut_ < MAX_AMOUNT);
        vm.assume(inFee_ < MAX_AMOUNT);
        vm.assume(amountOut_ > 0);

        ERC20Mock _tokenOut = REWARD_TOKEN;

        // given
        vm.mockCall(feePolicy, abi.encodeWithSignature("quoteAllocatedInFee(uint256)"), abi.encode(inFee_));
        _open(openAmount_);
        if (!isOpen_) _close(openAmount_);
        _tokenOut.mint(address(position), amountOut_);

        vm.startPrank(alice);
        if (isOpen_) {
            // when
            vm.expectRevert(Strategy.TokenCanNotBeTransferred.selector);
            position.transferOut(_tokenOut, 1);

            // then
            assertEq(_tokenOut.balanceOf(address(position)), amountOut_);
        } else {
            // when
            position.transferOut(_tokenOut, type(uint256).max);
            vm.expectRevert(Strategy.AmountGreaterThanMax.selector);
            position.transferOut(_tokenOut, 1);

            // then
            assertEq(_tokenOut.balanceOf(address(position)), 0);
        }

        vm.stopPrank();
    }
}

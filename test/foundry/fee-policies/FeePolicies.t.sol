// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {Test, console2} from "forge-std/Test.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {PackedUserOperation} from "kernel/interfaces/PackedUserOperation.sol";
import {IERC7579Account} from "kernel/interfaces/IERC7579Account.sol";
import {ExecLib} from "kernel/utils/ExecLib.sol";
import {KernelHelper} from "../helpers/KernelHelper.sol";
import {Addresses} from "../helpers/Addresses.sol";
import {MainnetAddresses} from "../helpers/MainnetAddresses.sol";
import {Constants} from "../helpers/Constants.sol";
import {ProtocolMockStrategy} from "src/mock/ProtocolMockStrategy.sol";
import {ProtocolMock} from "src/mock/ProtocolMock.sol";
import {PositionRegistry} from "src/PositionRegistry.sol";
import {FlatDepositWithdrawFeePolicy} from "src/fees/FlatDepositWithdrawFeePolicy.sol";
import {ApyTieredFeePolicy} from "src/fees/ApyTieredFeePolicy.sol";
import {ZeroedFeePolicy} from "src/fees/ZeroedFeePolicy.sol";
import {ISwapper} from "src/interfaces/external/ISwapper.sol";
import {IStrategy} from "src/interfaces/IStrategy.sol";
import {SwapAggregator, SwapParams} from "src/components/SwapAggregator.sol";

contract FeePolicies_Test is Test {
    IERC20 constant aDAI = IERC20(0x028171bCA77440897B824Ca71D1c56caC55b68A3);
    IERC20 constant vaDAI = IERC20(0x0538C8bAc84E95A9dF8aC10Aad17DbE81b9E36ee);
    IERC20 constant WETH = IERC20(0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2);

    uint256 constant DEPOSIT_AMOUNT = 100e18;

    address feeCollector = address(9876543210);
    address keeper = address(123456789);

    address alice;
    address smartAccount;
    uint256 alicePrivKey;
    uint256 zeroFeeId;
    uint256 flatFeeStrategyId;
    uint256 apyTieredFeeId;

    KernelHelper opHelper;
    ProtocolMock protocol;

    PositionRegistry positionRegistry;
    FlatDepositWithdrawFeePolicy flatDepositWithdrawFeePolicy;
    ApyTieredFeePolicy apyTieredFeePolicy;
    ZeroedFeePolicy zeroedFeePolicy;
    ProtocolMockStrategy strategy;
    SwapAggregator swapAggregator;

    function setUp() public {
        vm.createSelectFork(vm.envString("FORK_NODE_URL"), vm.envUint("FORK_BLOCK_NUMBER"));

        opHelper = new KernelHelper();
        protocol = new ProtocolMock();

        swapAggregator = new SwapAggregator(
            address(MainnetAddresses.SWAPPER),
            address(0),
            address(0),
            address(0),
            address(0),
            address(0),
            address(0)
        );
        strategy = new ProtocolMockStrategy();

        PositionRegistry positionRegistryImpl = new PositionRegistry();
        ERC1967Proxy positionRegistryProxy = new ERC1967Proxy{salt: bytes32(0)}(
            address(positionRegistryImpl),
            abi.encodeWithSelector(PositionRegistry.initialize.selector, address(this), feeCollector, swapAggregator)
        );
        positionRegistry = PositionRegistry(address(positionRegistryProxy));
        positionRegistry.updateFeeCollector(feeCollector);
        positionRegistry.updateSwapAggregator(swapAggregator);
        positionRegistry.addKeeper(keeper);

        flatDepositWithdrawFeePolicy = new FlatDepositWithdrawFeePolicy();
        vm.store(address(flatDepositWithdrawFeePolicy), Constants.INITIALIZABLE_STORAGE, bytes32(uint256(0)));
        flatDepositWithdrawFeePolicy.initialize(0.01e18, 0.02e18);

        apyTieredFeePolicy = new ApyTieredFeePolicy();
        vm.store(address(apyTieredFeePolicy), Constants.INITIALIZABLE_STORAGE, bytes32(uint256(0)));

        ApyTieredFeePolicy.FeeTier[] memory tiers = new ApyTieredFeePolicy.FeeTier[](2);
        tiers[0] = ApyTieredFeePolicy.FeeTier({apy: 0.2e18, fee: 0.1e18});
        tiers[1] = ApyTieredFeePolicy.FeeTier({apy: 0.5e18, fee: 0.2e18});

        apyTieredFeePolicy.initialize({tiers_: tiers, depositFee_: 0, withdrawFee_: 0});

        zeroedFeePolicy = new ZeroedFeePolicy();
        vm.store(address(zeroedFeePolicy), Constants.INITIALIZABLE_STORAGE, bytes32(uint256(0)));
        zeroedFeePolicy.initialize();

        zeroFeeId = positionRegistry.addStrategy(address(strategy), address(zeroedFeePolicy));
        flatFeeStrategyId = positionRegistry.addStrategy(address(strategy), address(flatDepositWithdrawFeePolicy));
        apyTieredFeeId = positionRegistry.addStrategy(address(strategy), address(apyTieredFeePolicy));

        (alice, alicePrivKey) = makeAddrAndKey("alice");
        smartAccount = opHelper.getSmartAccount(alice);

        deal(address(vaDAI), alice, DEPOSIT_AMOUNT);
        vm.startPrank(alice);
        vaDAI.approve(smartAccount, DEPOSIT_AMOUNT);
        vm.stopPrank();
    }

    function _openPosition(uint256 _strategyId) private returns (ProtocolMockStrategy _position) {
        uint256 _nonce = opHelper.getNonce(smartAccount);

        PackedUserOperation memory _transferOp;
        PackedUserOperation memory _transferInOp;
        PackedUserOperation memory _createPositionOp;
        PackedUserOperation memory _openOp;

        {
            _transferOp = opHelper.buildOperation({
                owner_: alice,
                ownerPrivKey_: alicePrivKey,
                nonce_: _nonce++,
                calldata_: abi.encodeWithSelector(
                    IERC7579Account.execute.selector,
                    ExecLib.encodeSimpleSingle(),
                    ExecLib.encodeSingle(
                        address(vaDAI),
                        0,
                        abi.encodeWithSelector(IERC20.transferFrom.selector, alice, smartAccount, DEPOSIT_AMOUNT)
                    )
                )
            });
        }

        _position = ProtocolMockStrategy(positionRegistry.getPositionAddress(smartAccount, _strategyId, 0));

        {
            bytes memory _calldata = abi.encodeWithSelector(
                IERC7579Account.execute.selector,
                ExecLib.encodeSimpleSingle(),
                ExecLib.encodeSingle(
                    address(vaDAI),
                    0,
                    abi.encodeWithSelector(IERC20.transfer.selector, address(_position), DEPOSIT_AMOUNT)
                )
            );

            _transferInOp = opHelper.buildOperation({
                owner_: alice,
                ownerPrivKey_: alicePrivKey,
                nonce_: _nonce++,
                calldata_: _calldata
            });
        }

        {
            bytes memory _createPositionCalldata = abi.encodeWithSelector(
                PositionRegistry.deployPosition.selector,
                smartAccount,
                _strategyId,
                0
            );

            _createPositionOp = opHelper.buildOperation({
                owner_: alice,
                ownerPrivKey_: alicePrivKey,
                nonce_: _nonce++,
                calldata_: abi.encodeWithSelector(
                    IERC7579Account.execute.selector,
                    ExecLib.encodeSimpleSingle(),
                    ExecLib.encodeSingle(address(positionRegistry), 0, _createPositionCalldata)
                )
            });
        }

        {
            bytes memory _positionParams = abi.encode(abi.encode(vaDAI), abi.encode(protocol));
            bytes memory _pushParams = abi.encode(
                aDAI, // borrowToken
                DEPOSIT_AMOUNT, // amountIn
                2e18 // leverage X
            );

            bytes memory _calldata = abi.encodeCall(
                IERC7579Account.execute,
                (
                    ExecLib.encodeSimpleSingle(),
                    ExecLib.encodeSingle(
                        address(_position),
                        0,
                        abi.encodeCall(IStrategy.open, (_positionParams, _pushParams))
                    )
                )
            );

            _openOp = opHelper.buildOperation({
                owner_: alice,
                ownerPrivKey_: alicePrivKey,
                nonce_: _nonce++,
                calldata_: _calldata
            });
        }

        PackedUserOperation[] memory _ops = new PackedUserOperation[](4);
        _ops[0] = _transferOp;
        _ops[1] = _transferInOp;
        _ops[2] = _createPositionOp;
        _ops[3] = _openOp;

        Addresses.ENTRYPOINT.handleOps(_ops, payable(smartAccount));

        uint256 _totalPositions = positionRegistry.positionsOf(smartAccount).length;
        assertEq(positionRegistry.positionsOf(smartAccount)[_totalPositions - 1], address(_position));
    }

    function _closePosition(ProtocolMockStrategy _position) private {
        (IERC20[] memory _tokens, uint256[] memory _claimable) = protocol.claimable();

        SwapParams[] memory _swapParams = new SwapParams[](_tokens.length);

        {
            for (uint256 i; i < _tokens.length; ++i) {
                _swapParams[i] = SwapParams({
                    executorIndex: 0,
                    tokenIn: _tokens[i],
                    tokenOut: _position.asset(),
                    amountIn: _claimable[i],
                    amountOutMin: 0,
                    receiver: address(_position),
                    refundAddress: address(_position),
                    callData: abi.encodeCall(
                        ISwapper.swapExactInput,
                        (address(_tokens[i]), address(_position.asset()), _claimable[i], 0, address(_position))
                    )
                });
            }
        }

        PackedUserOperation[] memory _ops = new PackedUserOperation[](2);
        uint256 _nonce = opHelper.getNonce(smartAccount);

        {
            bytes memory _pullParams = bytes("");
            bytes memory _callData = abi.encodeWithSelector(
                IERC7579Account.execute.selector,
                ExecLib.encodeSimpleSingle(),
                ExecLib.encodeSingle(address(_position), 0, abi.encodeWithSignature("close(bytes)", _pullParams))
            );
            PackedUserOperation memory _closeOp = opHelper.buildOperation({
                owner_: alice,
                ownerPrivKey_: alicePrivKey,
                nonce_: _nonce++,
                calldata_: _callData
            });
            _ops[0] = _closeOp;
        }

        {
            PackedUserOperation memory _transferOutOp = opHelper.buildOperation({
                owner_: alice,
                ownerPrivKey_: alicePrivKey,
                nonce_: _nonce++,
                calldata_: abi.encodeWithSelector(
                    IERC7579Account.execute.selector,
                    ExecLib.encodeSimpleSingle(),
                    ExecLib.encodeSingle(
                        address(_position),
                        0,
                        abi.encodeWithSignature("transferOut(address,uint256)", address(vaDAI), type(uint256).max)
                    )
                )
            });
            _ops[1] = _transferOutOp;
        }

        Addresses.ENTRYPOINT.handleOps(_ops, payable(smartAccount));
    }

    function testFlatDepositFeePolicy() public {
        // given
        ProtocolMockStrategy _position = _openPosition(flatFeeStrategyId);

        // when
        vm.prank(keeper);
        _position.collectPendingFees();

        // then
        assertEq(vaDAI.balanceOf(feeCollector), 1e18);
        assertEq(vaDAI.balanceOf(address(protocol)), 99e18);
    }

    function testFlatDepositAndWithdrawFeePolicy() public {
        // given
        ProtocolMockStrategy _position = _openPosition(flatFeeStrategyId);

        // when
        _closePosition(_position);

        // then
        assertEq(vaDAI.balanceOf(feeCollector), 3e18);
        assertEq(vaDAI.balanceOf(smartAccount), 97e18);
    }

    function testApyTieredPolicy() public {
        // given
        ProtocolMockStrategy _position = _openPosition(apyTieredFeeId);
        // ~40% APY
        vm.warp(block.timestamp + 180 days);
        deal(address(vaDAI), address(protocol), DEPOSIT_AMOUNT + 20e18);

        // when
        _closePosition(_position);

        // then
        assertApproxEqAbs(vaDAI.balanceOf(feeCollector), 2e18, 1e18);
        assertApproxEqAbs(vaDAI.balanceOf(smartAccount), 118e18, 1e18);
    }

    function testZeroedPolicy() public {
        // given
        ProtocolMockStrategy _position = _openPosition(zeroFeeId);

        // when
        _openPosition(zeroFeeId);
        _closePosition(_position);

        // then
        assertEq(vaDAI.balanceOf(feeCollector), 0);
        assertEq(vaDAI.balanceOf(smartAccount), 100e18);
    }
}

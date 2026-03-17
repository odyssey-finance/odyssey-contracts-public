// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {IDebtToken, ISyntheticToken} from "src/interfaces/external/ISynth.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {PackedUserOperation} from "kernel/interfaces/PackedUserOperation.sol";
import {IERC7579Account} from "kernel/interfaces/IERC7579Account.sol";
import {ExecLib} from "kernel/utils/ExecLib.sol";
import {KernelHelper} from "../helpers/KernelHelper.sol";
import {Addresses} from "../helpers/Addresses.sol";
import {MainnetAddresses} from "../helpers/MainnetAddresses.sol";
import {IStrategy} from "src/interfaces/IStrategy.sol";
import {SynthStrategy} from "src/strategies/SynthStrategy.sol";
import {PositionRegistry} from "src/PositionRegistry.sol";
import {ZeroedFeePolicy} from "src/fees/ZeroedFeePolicy.sol";
import {ISwapper} from "src/interfaces/external/ISwapper.sol";
import {Synth} from "src/components/Synth.sol";
import {Constants} from "../helpers/Constants.sol";
import {SwapAggregator, SwapParams} from "src/components/SwapAggregator.sol";

contract ZapInZapOut_Test is Test {
    ISyntheticToken constant msUSD = ISyntheticToken(0xab5eB14c09D416F0aC63661E57EDB7AEcDb9BEfA);

    uint256 constant USDC_AMOUNT_IN = 100e6;
    uint256 constant VAUSDC_EXPECTED_AMOUNT_IN = 91e18;
    uint256 constant VAUSDC_EXPECTED_AMOUNT_OUT = 90.9e18;

    address feeCollector = address(9876543210);

    address alice;
    uint256 alicePrivKey;
    address smartAccount;

    KernelHelper opHelper;

    PositionRegistry positionRegistry;
    ZeroedFeePolicy zeroedFeePolicy;

    SynthStrategy strategy;
    IStrategy position;
    uint256 strategyId;

    function setUp() public {
        vm.createSelectFork(vm.envString("FORK_NODE_URL"), vm.envUint("FORK_BLOCK_NUMBER"));

        opHelper = new KernelHelper();

        SwapAggregator swapAggregator = new SwapAggregator(
            address(MainnetAddresses.SWAPPER),
            address(0),
            address(0),
            address(0),
            address(0)
        );

        Synth synth = new Synth(MainnetAddresses.SYNTH_POOL);
        strategy = new SynthStrategy(synth);

        PositionRegistry positionRegistryImpl = new PositionRegistry();
        ERC1967Proxy positionRegistryProxy = new ERC1967Proxy{salt: bytes32(0)}(
            address(positionRegistryImpl),
            abi.encodeWithSelector(PositionRegistry.initialize.selector, address(this), feeCollector)
        );
        positionRegistry = PositionRegistry(address(positionRegistryProxy));
        positionRegistry.updateFeeCollector(feeCollector);
        positionRegistry.updateSwapAggregator(swapAggregator);

        zeroedFeePolicy = new ZeroedFeePolicy();
        vm.store(address(zeroedFeePolicy), Constants.INITIALIZABLE_STORAGE, bytes32(uint256(0)));
        zeroedFeePolicy.initialize();

        strategyId = positionRegistry.addStrategy(address(strategy), address(zeroedFeePolicy));

        (alice, alicePrivKey) = makeAddrAndKey("alice");
        smartAccount = opHelper.getSmartAccount(alice);

        deal(address(MainnetAddresses.USDC), alice, USDC_AMOUNT_IN);
        vm.startPrank(alice);
        MainnetAddresses.USDC.transfer(smartAccount, USDC_AMOUNT_IN);
        vm.stopPrank();

        position = IStrategy(positionRegistry.getPositionAddress(smartAccount, strategyId, 0));
    }

    function _open() private {
        uint256 _nonce = opHelper.getNonce(smartAccount);

        bytes memory _createPositionCalldata = abi.encodeWithSelector(
            PositionRegistry.deployPosition.selector,
            smartAccount,
            strategyId,
            0
        );

        PackedUserOperation memory _createPositionOp = opHelper.buildOperation({
            owner_: alice,
            ownerPrivKey_: alicePrivKey,
            nonce_: _nonce++,
            calldata_: abi.encodeWithSelector(
                IERC7579Account.execute.selector,
                ExecLib.encodeSimpleSingle(),
                ExecLib.encodeSingle(address(positionRegistry), 0, _createPositionCalldata)
            )
        });

        PackedUserOperation memory _approveOp = opHelper.buildOperation({
            owner_: alice,
            ownerPrivKey_: alicePrivKey,
            nonce_: _nonce++,
            calldata_: abi.encodeWithSelector(
                IERC7579Account.execute.selector,
                ExecLib.encodeSimpleSingle(),
                ExecLib.encodeSingle(
                    address(MainnetAddresses.USDC),
                    0,
                    abi.encodeWithSelector(IERC20.approve.selector, MainnetAddresses.SWAPPER, type(uint256).max)
                )
            )
        });

        PackedUserOperation memory _swapOp = opHelper.buildOperation({
            owner_: alice,
            ownerPrivKey_: alicePrivKey,
            nonce_: _nonce++,
            calldata_: abi.encodeWithSelector(
                IERC7579Account.execute.selector,
                ExecLib.encodeSimpleSingle(),
                ExecLib.encodeSingle(
                    address(MainnetAddresses.SWAPPER),
                    0,
                    abi.encodeWithSelector(
                        ISwapper.swapExactInput.selector,
                        MainnetAddresses.USDC,
                        MainnetAddresses.vaUSDC,
                        USDC_AMOUNT_IN,
                        0,
                        address(position)
                    )
                )
            )
        });

        PackedUserOperation memory _openOp = opHelper.buildOperation({
            owner_: alice,
            ownerPrivKey_: alicePrivKey,
            nonce_: _nonce++,
            calldata_: abi.encodeWithSelector(
                IERC7579Account.execute.selector,
                ExecLib.encodeSimpleSingle(),
                ExecLib.encodeSingle(
                    address(position),
                    0,
                    abi.encodeWithSelector(
                        IStrategy.open.selector,
                        abi.encode(abi.encode(MainnetAddresses.vaUSDC), abi.encode(msUSD)),
                        abi.encode(type(uint256).max, 2e18, 0)
                    )
                )
            )
        });

        PackedUserOperation[] memory _ops = new PackedUserOperation[](4);
        _ops[0] = _createPositionOp;
        _ops[1] = _approveOp;
        _ops[2] = _swapOp;
        _ops[3] = _openOp;

        Addresses.ENTRYPOINT.handleOps(_ops, payable(smartAccount));
    }

    function _close() private {
        uint256 _nonce = opHelper.getNonce(smartAccount);

        bytes memory _pullParams;
        uint256 _withdrawAmount;
        {
            IDebtToken _debtToken = MainnetAddresses.SYNTH_POOL.debtTokenOf(msUSD);
            (uint256 _repayAmount, ) = _debtToken.quoteRepayIn(_debtToken.balanceOf(address(position)));
            _withdrawAmount = MainnetAddresses.SYNTH_POOL.masterOracle().quote(
                address(msUSD),
                address(MainnetAddresses.vaUSDC),
                _repayAmount
            );
            _pullParams = abi.encode(
                _withdrawAmount,
                type(uint256).max,
                0 // _repayAmountMin
            );
        }

        PackedUserOperation memory _closeOp = opHelper.buildOperation({
            owner_: alice,
            ownerPrivKey_: alicePrivKey,
            nonce_: _nonce++,
            calldata_: abi.encodeWithSelector(
                IERC7579Account.execute.selector,
                ExecLib.encodeSimpleSingle(),
                ExecLib.encodeSingle(
                    address(position),
                    0,
                    abi.encodeWithSignature("close(bytes,bytes)", abi.encode(new SwapParams[](0), 0), _pullParams)
                )
            )
        });

        uint256 _swapAmountIn = (_withdrawAmount * 99_50) / 100_00;

        SwapParams memory _zapOut = SwapParams({
            executorIndex: 0,
            tokenIn: MainnetAddresses.vaUSDC,
            tokenOut: MainnetAddresses.USDC,
            amountIn: _swapAmountIn,
            receiver: smartAccount,
            callData: abi.encodeCall(
                ISwapper.swapExactInput,
                (
                    address(MainnetAddresses.vaUSDC),
                    address(MainnetAddresses.USDC),
                    _swapAmountIn,
                    0, // amountOutMin
                    smartAccount
                )
            )
        });

        PackedUserOperation memory _zapOutOp = opHelper.buildOperation({
            owner_: alice,
            ownerPrivKey_: alicePrivKey,
            nonce_: _nonce++,
            calldata_: abi.encodeWithSelector(
                IERC7579Account.execute.selector,
                ExecLib.encodeSimpleSingle(),
                ExecLib.encodeSingle(
                    address(position),
                    0,
                    abi.encodeWithSignature(
                        "transferOut(address,uint256,(uint8,address,address,uint256,address,bytes))",
                        address(MainnetAddresses.vaUSDC), // token
                        type(uint256).max, // amountOut
                        _zapOut
                    )
                )
            )
        });

        PackedUserOperation[] memory _ops = new PackedUserOperation[](2);
        _ops[0] = _closeOp;
        _ops[1] = _zapOutOp;

        Addresses.ENTRYPOINT.handleOps(_ops, payable(smartAccount));
    }

    function testZapIn() public {
        // given
        assertEq(MainnetAddresses.SYNTH_POOL.debtOf(address(position)), 0);

        // when
        _open();

        // then
        assertEq(
            address(IStrategy(positionRegistry.positionsOf(smartAccount)[0]).asset()),
            address(MainnetAddresses.vaUSDC)
        );
        assertEq(MainnetAddresses.vaUSDC.balanceOf(smartAccount), 0);
        assertEq(MainnetAddresses.USDC.balanceOf(smartAccount), 0);
        assertGt(MainnetAddresses.SYNTH_POOL.debtOf(address(position)), 0);
    }

    function testZapOut() public {
        // given
        _open();

        // when
        _close();

        // then
        assertGt(MainnetAddresses.USDC.balanceOf(smartAccount), 0);
        assertApproxEqAbs(MainnetAddresses.vaUSDC.balanceOf(smartAccount), 0, 0.5e18);
        assertApproxEqAbs(MainnetAddresses.SYNTH_POOL.debtOf(address(position)), 0, 2.5e18);
    }
}

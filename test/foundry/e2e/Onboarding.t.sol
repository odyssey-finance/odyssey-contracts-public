// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {MessageHashUtils} from "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {PackedUserOperation} from "kernel/interfaces/PackedUserOperation.sol";
import {IERC7579Account} from "kernel/interfaces/IERC7579Account.sol";
import {ExecLib, Execution} from "kernel/utils/ExecLib.sol";
import {IKernelFactory} from "src/interfaces/external/IKernel.sol";
import {VerifyingPaymaster, IEntryPoint} from "account-abstraction/samples/VerifyingPaymaster.sol";
import {KernelHelper} from "../helpers/KernelHelper.sol";
import {MainnetAddresses} from "../helpers/MainnetAddresses.sol";
import {Addresses} from "../helpers/Addresses.sol";
import {PositionRegistry} from "src/PositionRegistry.sol";
import {ZeroedFeePolicy} from "src/fees/ZeroedFeePolicy.sol";
import {MasterOracleMock} from "src/mock/MasterOracleMock.sol";
import {SynthStrategy} from "src/strategies/SynthStrategy.sol";
import {IBorrowStrategy} from "src/interfaces/IBorrowStrategy.sol";
import {Synth} from "src/components/Synth.sol";
import {FlashLoanExecutor, FlashLoanERC7579Executor} from "src/executors/flash-loan/FlashLoanERC7579Executor.sol";
import {IKernel, IKernelFactory} from "src/interfaces/external/IKernel.sol";
import {MODULE_TYPE_EXECUTOR} from "kernel/types/Constants.sol";
import {AaveV3FlashLoan} from "src/components/flash-loan/AaveV3FlashLoan.sol";
import {Constants} from "../helpers/Constants.sol";
import {SwapAggregator} from "src/components/SwapAggregator.sol";

interface IPaymaster {
    function getHash(
        PackedUserOperation calldata userOp,
        uint48 validUntil,
        uint48 validAfter
    ) external view returns (bytes32);

    function deposit() external payable;
}

contract Onboarding_Test is Test {
    using MessageHashUtils for bytes32;

    KernelHelper kernelHelper;
    MasterOracleMock oracle;

    address feeCollector = address(9876543210);

    IPaymaster paymaster;
    PositionRegistry positionRegistry;
    ZeroedFeePolicy zeroedFeePolicy;
    SynthStrategy strategy;
    FlashLoanExecutor executor;

    uint256 strategyId;

    address alice;
    uint256 alicePrivKey;
    address smartAccount;

    address paymasterSigner;
    uint256 paymasterSignerPrivKey;

    SynthStrategy position;

    uint256 constant DEPOSIT_AMOUNT = 100e18;

    function setUp() public {
        vm.createSelectFork(vm.envString("FORK_NODE_URL"), vm.envUint("FORK_BLOCK_NUMBER"));

        (alice, alicePrivKey) = makeAddrAndKey("alice-wallet");
        (paymasterSigner, paymasterSignerPrivKey) = makeAddrAndKey("paymasterSigner");

        kernelHelper = new KernelHelper();
        oracle = new MasterOracleMock();
        paymaster = IPaymaster(
            address(new VerifyingPaymaster(IEntryPoint(address(Addresses.ENTRYPOINT)), paymasterSigner))
        );

        PositionRegistry positionRegistryImpl = new PositionRegistry();
        SwapAggregator swapAggregator = new SwapAggregator(
            address(MainnetAddresses.SWAPPER),
            address(0),
            address(0),
            address(0),
            address(0),
            address(0),
            address(0)
        );

        ERC1967Proxy positionRegistryProxy = new ERC1967Proxy{salt: bytes32(0)}(
            address(positionRegistryImpl),
            abi.encodeWithSelector(PositionRegistry.initialize.selector, address(this), feeCollector)
        );
        positionRegistry = PositionRegistry(address(positionRegistryProxy));

        AaveV3FlashLoan aaveV3FlashLoan = new AaveV3FlashLoan(address(MainnetAddresses.AAVE_V3_POOL_ADDRESS_PROVIDER));
        FlashLoanExecutor.FlashLender[] memory _lenders = new FlashLoanExecutor.FlashLender[](1);
        _lenders[0] = FlashLoanExecutor.FlashLender({
            callbackSender: address(aaveV3FlashLoan.addressesProvider().getPool()),
            component: address(aaveV3FlashLoan)
        });

        executor = new FlashLoanERC7579Executor(swapAggregator, _lenders);

        zeroedFeePolicy = new ZeroedFeePolicy();
        vm.store(address(zeroedFeePolicy), Constants.INITIALIZABLE_STORAGE, bytes32(uint256(0)));
        zeroedFeePolicy.initialize();

        Synth synthModule = new Synth(MainnetAddresses.SYNTH_POOL);
        strategy = new SynthStrategy(synthModule);
        strategyId = positionRegistry.addStrategy(address(strategy), address(zeroedFeePolicy));

        deal(address(MainnetAddresses.vaUSDC), alice, DEPOSIT_AMOUNT);
    }

    function test_onboarding() external {
        deal(paymasterSigner, 10e18);
        vm.prank(paymasterSigner);
        paymaster.deposit{value: 10e18}();

        smartAccount = kernelHelper.getSmartAccount(alice); // create2 address
        position = SynthStrategy(positionRegistry.getPositionAddress(smartAccount, strategyId, 0)); // create 2 address

        // EOA must approve the smartAccount beforehand
        vm.prank(alice);
        MainnetAddresses.vaUSDC.approve(smartAccount, DEPOSIT_AMOUNT);

        Execution memory _installModule = Execution({
            target: address(smartAccount),
            value: 0,
            callData: abi.encodeWithSelector(
                IKernel.installModule.selector,
                MODULE_TYPE_EXECUTOR,
                address(executor),
                abi.encodePacked(address(0), abi.encode(abi.encodePacked("executorData"), abi.encodePacked("")))
            )
        });

        Execution memory _transfer = Execution({
            target: address(MainnetAddresses.vaUSDC),
            value: 0,
            callData: abi.encodeWithSelector(IERC20.transferFrom.selector, alice, position, DEPOSIT_AMOUNT)
        });

        Execution memory _deployPosition = Execution({
            target: address(positionRegistry),
            value: 0,
            callData: abi.encodeWithSelector(PositionRegistry.deployPosition.selector, smartAccount, strategyId, 0)
        });

        Execution memory _openPosition = Execution({
            target: address(position),
            value: 0,
            callData: abi.encodeCall(
                IBorrowStrategy.open,
                (address(MainnetAddresses.vaUSDC), abi.encode(MainnetAddresses.msUSD), DEPOSIT_AMOUNT, 50e18)
            )
        });

        Execution[] memory _execs = new Execution[](4);
        _execs[0] = _installModule;
        _execs[1] = _transfer;
        _execs[2] = _deployPosition;
        _execs[3] = _openPosition;

        // user operation args
        uint128 verificationGasLimit = 400_000;
        uint128 callGasLimit = 2_500_000;
        uint128 maxPriorityFeePerGas = 1e9;
        uint128 maxFeePerGas = 14e9;
        uint256 preVerificationGas = 150_000;

        // paymaster args
        uint48 validAfter = 0;
        uint48 validUntil = type(uint48).max;
        uint128 paymasterVerificationGasLimit = 100_000;
        uint128 paymasterPostOpGasLimit = 100_000;

        PackedUserOperation memory _op = PackedUserOperation({
            sender: smartAccount,
            nonce: kernelHelper.getNonce(smartAccount),
            initCode: abi.encodePacked(
                Addresses.KERNEL_FACTORY,
                abi.encodeWithSelector(IKernelFactory.createAccount.selector, kernelHelper.buildInitData(alice), 0)
            ),
            callData: abi.encodeWithSelector(
                IERC7579Account.execute.selector,
                ExecLib.encodeSimpleBatch(),
                ExecLib.encodeBatch(_execs)
            ),
            accountGasLimits: bytes32(abi.encodePacked(verificationGasLimit, callGasLimit)),
            preVerificationGas: preVerificationGas,
            gasFees: bytes32(abi.encodePacked(maxPriorityFeePerGas, maxFeePerGas)),
            paymasterAndData: abi.encodePacked(paymaster, paymasterVerificationGasLimit, paymasterPostOpGasLimit),
            signature: ""
        });

        // Append paymaster signature
        bytes32 _paymasterHash = paymaster.getHash(_op, validUntil, validAfter).toEthSignedMessageHash();
        (uint8 pmV, bytes32 pmR, bytes32 pmS) = vm.sign(paymasterSignerPrivKey, _paymasterHash);
        bytes memory _pmSignature = abi.encodePacked(pmR, pmS, pmV);
        _op.paymasterAndData = abi.encodePacked(
            paymaster,
            paymasterVerificationGasLimit,
            paymasterPostOpGasLimit,
            abi.encode(validUntil, validAfter),
            _pmSignature
        );

        // Append user operation signature
        bytes32 _opHash = Addresses.ENTRYPOINT.getUserOpHash(_op).toEthSignedMessageHash();
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(alicePrivKey, _opHash);
        bytes memory _opSignature = abi.encodePacked(r, s, v);
        _op.signature = _opSignature;

        PackedUserOperation[] memory _ops = new PackedUserOperation[](1);
        _ops[0] = _op;

        uint256 _eoaBalanceBefore = alice.balance;
        uint256 _paymasterBalanceBefore = Addresses.ENTRYPOINT.balanceOf(address(paymaster));

        Addresses.ENTRYPOINT.handleOps(_ops, payable(alice)); // refund alice's EOA

        uint256 _eoaBalanceAfter = alice.balance;
        uint256 _paymasterBalanceAfter = Addresses.ENTRYPOINT.balanceOf(address(paymaster));

        uint256 _opCost = _paymasterBalanceBefore - _paymasterBalanceAfter;
        assertEq(_eoaBalanceAfter, _eoaBalanceBefore + _opCost);

        assertApproxEqAbs(_opCost, 0.002e18, 0.0005e18);
        uint256 _totalPositions = positionRegistry.positionsOf(smartAccount).length;
        assertEq(positionRegistry.positionsOf(smartAccount)[_totalPositions - 1], address(position));
    }

    function test_walletOnly() external {
        deal(paymasterSigner, 10e18);
        vm.prank(paymasterSigner);
        paymaster.deposit{value: 10e18}();

        smartAccount = kernelHelper.getSmartAccount(alice); // create2 address

        console.log("Smart Account:", smartAccount);

        Execution[] memory _execs = new Execution[](0);

        // user operation args
        uint128 verificationGasLimit = 400_000;
        uint128 callGasLimit = 200_000;
        uint128 maxPriorityFeePerGas = 1e9;
        uint128 maxFeePerGas = 14e9;
        uint256 preVerificationGas = 150_000;

        // paymaster args
        uint48 validAfter = 0;
        uint48 validUntil = type(uint48).max;
        uint128 paymasterVerificationGasLimit = 100_000;
        uint128 paymasterPostOpGasLimit = 100_000;

        PackedUserOperation memory _op = PackedUserOperation({
            sender: smartAccount,
            nonce: kernelHelper.getNonce(smartAccount),
            initCode: abi.encodePacked(
                Addresses.KERNEL_FACTORY,
                abi.encodeWithSelector(IKernelFactory.createAccount.selector, kernelHelper.buildInitData(alice), 0)
            ),
            callData: abi.encodeWithSelector(
                IERC7579Account.execute.selector,
                ExecLib.encodeSimpleBatch(),
                ExecLib.encodeBatch(_execs)
            ),
            accountGasLimits: bytes32(abi.encodePacked(verificationGasLimit, callGasLimit)),
            preVerificationGas: preVerificationGas,
            gasFees: bytes32(abi.encodePacked(maxPriorityFeePerGas, maxFeePerGas)),
            paymasterAndData: abi.encodePacked(paymaster, paymasterVerificationGasLimit, paymasterPostOpGasLimit),
            signature: ""
        });

        // Append paymaster signature
        bytes32 _paymasterHash = paymaster.getHash(_op, validUntil, validAfter).toEthSignedMessageHash();
        (uint8 pmV, bytes32 pmR, bytes32 pmS) = vm.sign(paymasterSignerPrivKey, _paymasterHash);
        bytes memory _pmSignature = abi.encodePacked(pmR, pmS, pmV);
        _op.paymasterAndData = abi.encodePacked(
            paymaster,
            paymasterVerificationGasLimit,
            paymasterPostOpGasLimit,
            abi.encode(validUntil, validAfter),
            _pmSignature
        );

        // Append user operation signature
        bytes32 _opHash = Addresses.ENTRYPOINT.getUserOpHash(_op).toEthSignedMessageHash();
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(alicePrivKey, _opHash);
        bytes memory _opSignature = abi.encodePacked(r, s, v);
        _op.signature = _opSignature;

        PackedUserOperation[] memory _ops = new PackedUserOperation[](1);
        _ops[0] = _op;

        uint256 _eoaBalanceBefore = alice.balance;
        uint256 _paymasterBalanceBefore = Addresses.ENTRYPOINT.balanceOf(address(paymaster));

        Addresses.ENTRYPOINT.handleOps(_ops, payable(alice)); // refund alice's EOA

        uint256 _eoaBalanceAfter = alice.balance;
        uint256 _paymasterBalanceAfter = Addresses.ENTRYPOINT.balanceOf(address(paymaster));

        uint256 _opCost = _paymasterBalanceBefore - _paymasterBalanceAfter;
        assertEq(_eoaBalanceAfter, _eoaBalanceBefore + _opCost);
        assertApproxEqAbs(_opCost, 0.00042e18, 0.0001e18);
        assertGt(smartAccount.code.length, 0);
    }
}

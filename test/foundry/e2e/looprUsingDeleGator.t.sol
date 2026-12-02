// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {Test} from "forge-std/Test.sol";
import {AaveV3} from "src/components/AaveV3.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {PositionRegistry} from "src/PositionRegistry.sol";
import {ISwapper} from "src/interfaces/external/ISwapper.sol";
import {IMasterOracle} from "src/interfaces/external/IMasterOracle.sol";
import {AaveV3BorrowStrategy} from "src/strategies/AaveV3BorrowStrategy.sol";
import {IBorrowStrategy} from "src/interfaces/IBorrowStrategy.sol";
import {MessageHashUtils} from "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ExecLib} from "kernel/utils/ExecLib.sol";
import {MorphoFlashLoan} from "src/components/flash-loan/MorphoFlashLoan.sol";
import {IERC7579Account} from "kernel/interfaces/IERC7579Account.sol";
import {ZeroedFeePolicy} from "src/fees/ZeroedFeePolicy.sol";
import {BaseAddresses as Addresses} from "../helpers/BaseAddresses.sol";
import {FlashLoanExecutor, FlashLoanERC7710Executor} from "src/executors/flash-loan/FlashLoanERC7710Executor.sol";
import {SwapParams, SwapAggregator} from "src/components/SwapAggregator.sol";
import {IDelegationManager} from "src/interfaces/external/IMetaMask.sol";
import {Execution as KernelExecution} from "kernel/utils/ExecLib.sol";
import {Delegation, Caveat} from "src/dependencies/delegation-framework/utils/Types.sol";
import {DeleGatorHelper} from "test/foundry/helpers/DeleGatorHelper.sol";

interface IDeleGator {
    function delegationManager() external view returns (IDelegationManager);
}

contract LooprDeleGator_test is Test {
    using MessageHashUtils for bytes32;

    address METAMASK_DELEGATOR_BASE = 0x63c0c19a282a1B52b07dD5a65b58948A07DAE32B;

    FlashLoanERC7710Executor fleExecutor;

    address alice;
    uint256 alicePrivKey;

    IDelegationManager delegationManager;

    AaveV3 aaveV3;

    IBorrowStrategy internal strategy;
    IBorrowStrategy internal position;

    IMasterOracle oracle = Addresses.MASTER_ORACLE;
    ISwapper swapper = ISwapper(Addresses.SWAPPER);
    SwapAggregator swapAggregator;
    IERC20 WETH = IERC20(Addresses.WETH);
    IERC20 USDC = IERC20(Addresses.USDC);
    IERC20 DEPOSIT_TOKEN = WETH;
    IERC20 BORROW_TOKEN = USDC;
    address feeCollector = address(9876543210);
    PositionRegistry positionRegistry;
    ZeroedFeePolicy zeroedFeePolicy;
    uint256 strategyId;

    function setUp() public {
        vm.createSelectFork(vm.envString("BASE_FORK_NODE_URL"), vm.envUint("BASE_FORK_BLOCK_NUMBER"));

        swapAggregator = new SwapAggregator(
            address(swapper),
            address(0),
            address(0),
            address(0),
            address(0),
            address(0),
            address(0)
        );
        PositionRegistry positionRegistryImpl = new PositionRegistry();
        ERC1967Proxy positionRegistryProxy = new ERC1967Proxy{salt: bytes32(0)}(
            address(positionRegistryImpl),
            abi.encodeWithSelector(PositionRegistry.initialize.selector, address(this), feeCollector)
        );
        positionRegistry = PositionRegistry(address(positionRegistryProxy));
        positionRegistry.updateFeeCollector(feeCollector);
        positionRegistry.updateSwapAggregator(swapAggregator);

        ZeroedFeePolicy zeroedFeePolicyImpl = new ZeroedFeePolicy();
        ERC1967Proxy zeroedFeePolicyProxy = new ERC1967Proxy{salt: bytes32(0)}(
            address(zeroedFeePolicyImpl),
            abi.encodeWithSelector(ZeroedFeePolicy.initialize.selector, address(positionRegistry))
        );
        zeroedFeePolicy = ZeroedFeePolicy(address(zeroedFeePolicyProxy));

        aaveV3 = new AaveV3(Addresses.AAVE_V3_POOL_ADDRESS_PROVIDER);
        strategy = new AaveV3BorrowStrategy(aaveV3);

        strategyId = positionRegistry.addStrategy(address(strategy), address(zeroedFeePolicy));

        (alice, alicePrivKey) = makeAddrAndKey("alice");

        // convert EOA to Smart account
        vm.signAndAttachDelegation(METAMASK_DELEGATOR_BASE, alicePrivKey);
        delegationManager = IDelegationManager(address(IDeleGator(payable(alice)).delegationManager()));

        FlashLoanExecutor.FlashLender[] memory _lenders = new FlashLoanExecutor.FlashLender[](1);
        MorphoFlashLoan morphoFlashLoan = new MorphoFlashLoan(address(Addresses.MORPHO));

        _lenders[0] = FlashLoanExecutor.FlashLender(address(Addresses.MORPHO), address(morphoFlashLoan));

        fleExecutor = new FlashLoanERC7710Executor(address(delegationManager), swapAggregator, _lenders);

        position = IBorrowStrategy(
            address(
                new ERC1967Proxy{salt: bytes32(0)}(
                    address(strategy),
                    abi.encodeWithSignature("initialize(uint256,address,address)", strategyId, alice, positionRegistry)
                )
            )
        );
    }

    function test_looprUsingDeleGator() external {
        Delegation memory delegation_ = Delegation({
            delegate: address(fleExecutor),
            delegator: alice,
            authority: delegationManager.ROOT_AUTHORITY(),
            caveats: new Caveat[](0),
            salt: 0,
            signature: hex""
        });

        DeleGatorHelper deleGatorHelper = new DeleGatorHelper();

        delegation_ = deleGatorHelper.signDelegation(alicePrivKey, delegation_);

        // Root authority to FLE. This is kind of installing module/executor to the smart account.
        vm.prank(address(alice));
        fleExecutor.authorize(delegation_);

        uint256 marginAmount_ = 1e18;
        deal(address(DEPOSIT_TOKEN), address(position), marginAmount_);
        uint256 healthFactor = position.healthFactor();
        assertEq(healthFactor, type(uint256).max);
        _executeLooprCall(alice, marginAmount_, 3e18);
        healthFactor = position.healthFactor();
        assertTrue(healthFactor > 1e18 && healthFactor < 2e18, "Health factor should be between 1e18 and 2e18");
    }

    function _executeLooprCall(address smartAccount_, uint256 marginAmount_, uint256 leverageX_) internal {
        bytes memory _positionParams = abi.encode(abi.encode(DEPOSIT_TOKEN), abi.encode(BORROW_TOKEN, 0));
        uint256 _flashLoanAmount = ((leverageX_ - 1e18) * marginAmount_) / 1e18;

        KernelExecution[] memory _fleExecutions = new KernelExecution[](2);
        {
            uint256 _depositAmount = marginAmount_ + _flashLoanAmount;
            uint256 _flashLoanAmountInBorrowToken = oracle.quote(
                address(DEPOSIT_TOKEN),
                address(BORROW_TOKEN),
                _flashLoanAmount
            );
            uint256 _borrowAmount = (_flashLoanAmountInBorrowToken * 1.005e18) / 1e18;
            bytes memory _pushParams = abi.encode(_depositAmount, _borrowAmount);
            bytes memory _featureCalldata = abi.encodeWithSignature("open(bytes,bytes)", _positionParams, _pushParams);
            _fleExecutions[0] = KernelExecution({target: address(position), value: 0, callData: _featureCalldata});
            _fleExecutions[1] = KernelExecution({
                target: address(position),
                value: 0,
                callData: abi.encodeWithSignature(
                    "transferOut(address,address,uint256,(uint8,address,address,uint256,uint256,address,address,bytes))",
                    BORROW_TOKEN,
                    address(fleExecutor),
                    _borrowAmount,
                    SwapParams({
                        executorIndex: 0,
                        tokenIn: BORROW_TOKEN,
                        tokenOut: DEPOSIT_TOKEN,
                        amountIn: _borrowAmount,
                        amountOutMin: 0,
                        receiver: address(fleExecutor),
                        refundAddress: address(fleExecutor),
                        callData: abi.encodeCall(
                            ISwapper.swapExactInput,
                            (
                                address(BORROW_TOKEN),
                                address(DEPOSIT_TOKEN),
                                _borrowAmount,
                                0, // amountOutMin
                                address(fleExecutor)
                            )
                        )
                    })
                )
            });
        }
        bytes memory _startCall;

        {
            SwapParams memory _zapInParams = SwapParams({
                executorIndex: 0,
                tokenIn: IERC20(address(0)),
                tokenOut: IERC20(address(0)),
                amountIn: 0,
                amountOutMin: 0,
                receiver: address(0),
                refundAddress: address(0),
                callData: ""
            });
            _startCall = abi.encodeCall(
                FlashLoanExecutor.start,
                (DEPOSIT_TOKEN, _flashLoanAmount, address(position), _zapInParams, _fleExecutions, alice)
            );
        }

        vm.prank(address(smartAccount_));
        IERC7579Account(smartAccount_).execute(
            ExecLib.encodeSimpleSingle(),
            ExecLib.encodeSingle(address(fleExecutor), 0, _startCall)
        );
    }
}

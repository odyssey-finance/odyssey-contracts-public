// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {console2, Test} from "forge-std/Test.sol";
import {MessageHashUtils} from "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ExecLib} from "kernel/utils/ExecLib.sol";
import {IKernelFactory} from "src/interfaces/external/IKernel.sol";
import {MorphoFlashLoan} from "src/components/flash-loan/MorphoFlashLoan.sol";
import {BaseAddresses as Addresses} from "../helpers/BaseAddresses.sol";
import {MasterOracleMock} from "src/mock/MasterOracleMock.sol";
import {FlashLoanExecutor, FlashLoanERC7710Executor} from "src/executors/flash-loan/FlashLoanERC7710Executor.sol";
import {IKernel, IKernelFactory} from "src/interfaces/external/IKernel.sol";
import {SwapParams, SwapAggregator} from "src/components/SwapAggregator.sol";
import {IDelegationManager} from "src/interfaces/external/IMetaMask.sol";
import {EncoderLib} from "src/dependencies/delegation-framework/libraries/EncoderLib.sol";
import {ExecutionLib} from "@erc7579/lib/ExecutionLib.sol";
import {ModeLib} from "@erc7579/lib/ModeLib.sol";
import {Execution as KernelExecution} from "kernel/utils/ExecLib.sol";
import {Delegation, Caveat, PackedUserOperation, Execution, ModeCode} from "src/dependencies/delegation-framework/utils/Types.sol";

interface IDeleGator {
    function delegationManager() external view returns (IDelegationManager);
}

interface IPaymaster {
    function getHash(
        PackedUserOperation calldata userOp,
        uint48 validUntil,
        uint48 validAfter
    ) external view returns (bytes32);

    function deposit() external payable;
}

contract DeleGator is Test {
    using MessageHashUtils for bytes32;

    address METAMASK_DELEGATOR_BASE = 0x63c0c19a282a1B52b07dD5a65b58948A07DAE32B;
    uint256 constant DEPOSIT_AMOUNT = 100e18;

    MasterOracleMock oracle;

    FlashLoanERC7710Executor executor;

    address alice;
    uint256 alicePrivKey;

    address bob;
    uint256 bobPrivKey;

    IDelegationManager delegationManager;

    ModeCode public singleDefaultMode = ModeLib.encodeSimpleSingle();
    ModeCode public batchDefaultMode = ModeLib.encodeSimpleBatch();

    /// @notice Uses the private key to sign a hash.
    function signHash_EOA(uint256 _privateKey, bytes32 _hash) public pure returns (bytes memory signature_) {
        (uint8 v_, bytes32 r_, bytes32 s_) = vm.sign(_privateKey, _hash);
        signature_ = abi.encodePacked(r_, s_, v_);
    }

    function signDelegation(
        uint256 _privateKey,
        Delegation memory _delegation
    ) public view returns (Delegation memory delegation_) {
        bytes32 delegationHash_ = EncoderLib._getDelegationHash(_delegation);
        bytes32 domainHash_ = delegationManager.getDomainHash();
        bytes32 typedDataHash_ = MessageHashUtils.toTypedDataHash(domainHash_, delegationHash_);
        delegation_ = Delegation({
            delegate: _delegation.delegate,
            delegator: _delegation.delegator,
            authority: _delegation.authority,
            caveats: _delegation.caveats,
            salt: _delegation.salt,
            signature: signHash_EOA(_privateKey, typedDataHash_)
        });
    }

    function setUp() public {
        vm.createSelectFork(vm.envString("BASE_FORK_NODE_URL"), vm.envUint("BASE_FORK_BLOCK_NUMBER"));

        (alice, alicePrivKey) = makeAddrAndKey("alice");
        (bob, bobPrivKey) = makeAddrAndKey("bob");
        vm.signAndAttachDelegation(METAMASK_DELEGATOR_BASE, alicePrivKey);
        delegationManager = IDelegationManager(address(IDeleGator(payable(alice)).delegationManager()));
        oracle = new MasterOracleMock();

        FlashLoanExecutor.FlashLender[] memory _lenders = new FlashLoanExecutor.FlashLender[](1);
        MorphoFlashLoan morphoFlashLoan = new MorphoFlashLoan(address(Addresses.MORPHO));

        _lenders[0] = FlashLoanExecutor.FlashLender(address(Addresses.MORPHO), address(morphoFlashLoan));

        executor = new FlashLoanERC7710Executor(
            address(delegationManager),
            new SwapAggregator(address(123), address(0), address(0), address(0), address(0), address(0), address(0)),
            _lenders
        );
    }

    function test_redeemDelegation() external {
        deal(address(Addresses.WETH), alice, 100e18);
        Delegation memory delegation_ = Delegation({
            delegate: address(executor),
            delegator: alice,
            authority: delegationManager.ROOT_AUTHORITY(),
            caveats: new Caveat[](0),
            salt: 0,
            signature: hex""
        });

        bytes[] memory permissionContexts_ = new bytes[](1);

        // Sign delegations
        delegation_ = signDelegation(alicePrivKey, delegation_);

        Delegation[] memory delegations = new Delegation[](1);
        delegations[0] = delegation_;
        permissionContexts_[0] = abi.encode(delegations);

        bytes[] memory executionCallDatas_ = new bytes[](1);
        // encoded call data of transfer
        executionCallDatas_[0] = ExecutionLib.encodeSingle(
            address(Addresses.WETH),
            0,
            abi.encodeWithSelector(IERC20.transfer.selector, bob, 2e18)
        );

        ModeCode[] memory _oneSingularMode = new ModeCode[](1);
        _oneSingularMode[0] = singleDefaultMode;
        console2.log("1");
        console2.log("alice balance before", Addresses.WETH.balanceOf(alice));
        console2.log("bob balance before", Addresses.WETH.balanceOf(bob));
        vm.prank(address(executor));
        delegationManager.redeemDelegations(permissionContexts_, _oneSingularMode, executionCallDatas_);
    }

    function test_flashLoanAndRedeemDelegation() external {
        Delegation memory delegation_ = Delegation({
            delegate: address(executor),
            delegator: alice,
            authority: delegationManager.ROOT_AUTHORITY(),
            caveats: new Caveat[](0),
            salt: 0,
            signature: hex""
        });

        uint256 flashLoanAmount_ = 3e18;

        delegation_ = signDelegation(alicePrivKey, delegation_);

        KernelExecution[] memory fleExecutions = new KernelExecution[](2);
        fleExecutions[0] = KernelExecution({
            target: address(Addresses.WETH),
            value: 0,
            callData: abi.encodeWithSelector(IERC20.transfer.selector, executor, flashLoanAmount_)
        });

        vm.startPrank(address(alice));
        executor.authorize(delegation_);
        executor.start(
            Addresses.WETH,
            flashLoanAmount_,
            alice,
            SwapParams(0, IERC20(address(0)), IERC20(address(0)), 0, 0, address(0), address(0), new bytes(0)),
            fleExecutions,
            alice
        );
        vm.stopPrank();
    }
}

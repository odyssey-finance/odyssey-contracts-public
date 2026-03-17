// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {MessageHashUtils} from "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {PackedUserOperation} from "kernel/interfaces/PackedUserOperation.sol";
import {IERC7579Account} from "kernel/interfaces/IERC7579Account.sol";
import {ExecLib, ExecMode, Execution} from "kernel/utils/ExecLib.sol";
import {IKernel, IKernelFactory} from "src/interfaces/external/IKernel.sol";
import {IEntryPoint} from "kernel/interfaces/IEntryPoint.sol";
import {IEntryPoint as IEntryPointAA} from "account-abstraction/interfaces/IEntryPoint.sol";
import {ValidatorLib, ValidationId} from "kernel/utils/ValidationTypeLib.sol";
import {MODULE_TYPE_EXECUTOR, MODULE_TYPE_VALIDATOR} from "kernel/types/Constants.sol";
import {IValidator} from "kernel/interfaces/IERC7579Modules.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {VerifyingPaymaster} from "account-abstraction/samples/VerifyingPaymaster.sol";
import {PositionRegistry} from "src/PositionRegistry.sol";
import {ZeroedFeePolicy} from "src/fees/ZeroedFeePolicy.sol";
import {SynthStrategy} from "src/strategies/SynthStrategy.sol";
import {IStrategy} from "src/interfaces/IStrategy.sol";
import {Synth} from "src/components/Synth.sol";
import {FlashLoanExecutor, FlashLoanERC7579Executor} from "src/executors/flash-loan/FlashLoanERC7579Executor.sol";
import {AaveV3FlashLoan} from "src/components/flash-loan/AaveV3FlashLoan.sol";
import {SwapAggregator} from "src/components/SwapAggregator.sol";
import {KernelHelper} from "../helpers/KernelHelper.sol";
import {MainnetAddresses} from "../helpers/MainnetAddresses.sol";
import {Addresses} from "../helpers/Addresses.sol";
import {Constants} from "../helpers/Constants.sol";

/// @dev Minimal interface to read ECDSAValidator public storage
interface IECDSAValidator {
    function ecdsaValidatorStorage(address smartAccount) external view returns (address owner);
}

/**
 * @title KernelMisc_Test
 * @notice Miscellaneous tests demonstrating various Kernel SCA capabilities:
 *
 *  1. Factory createAccount — what account.call(data) does (calls initialize)
 *  2. EOA direct execute() — single call, batch call, ETH send, approve, transferFrom
 *  3. Access control — non-owner cannot call execute()
 *  4. SCA receiving ETH
 *  5. handleOps path — same operations via EntryPoint
 *  6. Gas comparison — direct execute() vs handleOps
 */
contract KernelMisc_Test is Test {
    using MessageHashUtils for bytes32;

    KernelHelper kernelHelper;

    address alice;
    uint256 alicePrivKey;
    address smartAccount;

    IECDSAValidator ecdsaValidator = IECDSAValidator(address(Addresses.ECDSA_VALIDATOR));

    function setUp() public {
        vm.createSelectFork(vm.envString("FORK_NODE_URL"), vm.envUint("FORK_BLOCK_NUMBER"));

        (alice, alicePrivKey) = makeAddrAndKey("alice");
        kernelHelper = new KernelHelper();

        // Deploy Alice's SCA via factory — this is where account.call(data) happens
        smartAccount = Addresses.KERNEL_FACTORY.createAccount(kernelHelper.buildInitData(alice), 0);

        // Fund alice's EOA with ETH for gas
        deal(alice, 10 ether);
    }

    /// @notice EOA calls execute() with batch mode — 2 transfers atomically
    function test_directExecute_batchCall() external {
        deal(address(MainnetAddresses.USDC), smartAccount, 1000e6);
        deal(address(MainnetAddresses.DAI), smartAccount, 1000e18);

        address recipient1 = address(0xBEEF);
        address recipient2 = address(0xCAFE);

        Execution[] memory execs = new Execution[](2);
        execs[0] = Execution({
            target: address(MainnetAddresses.USDC),
            value: 0,
            callData: abi.encodeWithSelector(IERC20.transfer.selector, recipient1, 100e6)
        });
        execs[1] = Execution({
            target: address(MainnetAddresses.DAI),
            value: 0,
            callData: abi.encodeWithSelector(IERC20.transfer.selector, recipient2, 200e18)
        });

        vm.prank(alice);
        IERC7579Account(smartAccount).execute(ExecLib.encodeSimpleBatch(), ExecLib.encodeBatch(execs));

        assertEq(MainnetAddresses.USDC.balanceOf(recipient1), 100e6);
        assertEq(MainnetAddresses.DAI.balanceOf(recipient2), 200e18);
    }

    /// @notice Direct path: EOA calls createAccount() then execute() — TWO calls, but can be
    ///         done in one tx if wrapped in a multicall/batch helper.
    ///         However, plain EOA cannot do both in one tx natively.
    function test_createAndExecute_directPath_twoSteps() external {
        // Create a NEW user (charlie) whose SCA doesn't exist yet
        (address charlie, ) = makeAddrAndKey("charlie");
        address charlieSCA = kernelHelper.getSmartAccount(charlie);

        assertEq(charlieSCA.code.length, 0, "Charlie's SCA should not exist yet");

        deal(address(MainnetAddresses.USDC), charlie, 1000e6);
        deal(charlie, 10 ether);

        // Charlie approves the not-yet-deployed SCA address
        vm.prank(charlie);
        MainnetAddresses.USDC.approve(charlieSCA, 500e6);

        // Step 1: Deploy SCA — anyone can call createAccount, charlie does it himself
        vm.prank(charlie);
        Addresses.KERNEL_FACTORY.createAccount(kernelHelper.buildInitData(charlie), 0);
        assertGt(charlieSCA.code.length, 0, "Charlie's SCA now exists");

        // Step 2: Execute — charlie calls execute() on his SCA
        address destination = makeAddr("charlieDestination");
        vm.prank(charlie);
        IERC7579Account(charlieSCA).execute(
            ExecLib.encodeSimpleSingle(),
            ExecLib.encodeSingle(
                address(MainnetAddresses.USDC),
                0,
                abi.encodeWithSelector(IERC20.transferFrom.selector, charlie, destination, 500e6)
            )
        );

        assertEq(MainnetAddresses.USDC.balanceOf(destination), 500e6, "Destination got USDC");
        assertEq(MainnetAddresses.USDC.balanceOf(charlieSCA), 0, "SCA holds ZERO");
    }

    // ========================================================================
    // Test 9: ONE-TRANSACTION ONBOARDING — create account + deploy position + open position
    //         Uses Kernel v3.3 initConfig to install executor module during initialize()
    //         All steps happen in a single handleOps call via EntryPoint
    // ========================================================================

    // ========================================================================
    // Test 10: Production SCA (on-chain ECDSAValidator 0x845A v3.0)
    //          Can the owner transfer ownership using same validator or new one?
    //
    //   Path A: changeRootValidator(same validator) -> NO-OP (onInstall skipped)
    //   Path B: installModule(same validator)       -> REVERTS (AlreadyInitialized)
    //   Path C: changeRootValidator(new validator)   -> WORKS (fresh storage)
    //
    //   Conclusion: Production users MUST deploy a new ECDSAValidator instance
    //               to transfer SCA ownership. Same-validator paths fail.
    // ========================================================================

    function test_productionSCA_ownershipTransfer_oldValidator() external {
        // setUp's smartAccount uses on-chain ECDSAValidator (0x845ADb2C...) + alice as owner
        assertEq(ecdsaValidator.ecdsaValidatorStorage(smartAccount), alice, "Alice owns production SCA");

        address bob = makeAddr("bob");
        ValidationId sameValidatorId = ValidatorLib.validatorToIdentifier(
            IValidator(address(Addresses.ECDSA_VALIDATOR))
        );

        // --- Path A: changeRootValidator with SAME validator address ---
        // Validator is already installed as root, so Kernel's check
        // `if (hook == HOOK_MODULE_NOT_INSTALLED)` is FALSE
        // => _installValidation is SKIPPED => onInstall never called => owner unchanged
        vm.prank(alice);
        IKernel(smartAccount).changeRootValidator(
            sameValidatorId,
            address(0),
            abi.encodePacked(bob), // tries to set bob as new owner
            hex""
        );
        assertEq(
            ecdsaValidator.ecdsaValidatorStorage(smartAccount),
            alice,
            "Path A: owner unchanged - changeRootValidator skips onInstall for already-installed validator"
        );

        // --- Path B: installModule with SAME validator address ---
        // _installValidation calls onInstall, but on-chain ECDSAValidator v3.0
        // reverts with AlreadyInitialized because this SCA already has an owner stored
        bytes memory validatorInitData = abi.encodePacked(
            address(0), // hook
            abi.encode(
                abi.encodePacked(bob), // validatorData: new owner
                hex"" // hookData
            )
        );
        vm.prank(alice);
        vm.expectRevert(); // AlreadyInitialized(smartAccount)
        IKernel(smartAccount).installModule(
            MODULE_TYPE_VALIDATOR,
            address(Addresses.ECDSA_VALIDATOR),
            validatorInitData
        );
        assertEq(
            ecdsaValidator.ecdsaValidatorStorage(smartAccount),
            alice,
            "Path B: owner unchanged - installModule reverts due to AlreadyInitialized"
        );

        // --- Path C: changeRootValidator with a FRESH validator instance ---
        // Deploy new ECDSAValidator clone via vm.etch => fresh storage => onInstall succeeds
        address freshValidator = makeAddr("freshECDSAValidator");
        vm.etch(freshValidator, address(Addresses.ECDSA_VALIDATOR).code);
        ValidationId freshValidatorId = ValidatorLib.validatorToIdentifier(IValidator(freshValidator));

        vm.prank(alice);
        IKernel(smartAccount).changeRootValidator(freshValidatorId, address(0), abi.encodePacked(bob), hex"");
        // bob is now the owner via the fresh validator
        assertEq(
            IECDSAValidator(freshValidator).ecdsaValidatorStorage(smartAccount),
            bob,
            "Path C: bob is owner via fresh validator"
        );

        // alice can no longer call execute
        vm.prank(alice);
        vm.expectRevert();
        IERC7579Account(smartAccount).execute(
            ExecLib.encodeSimpleSingle(),
            ExecLib.encodeSingle(address(0xBEEF), 0, "")
        );

        // bob CAN call execute
        deal(address(MainnetAddresses.USDC), smartAccount, 100e6);
        address recipient = makeAddr("prodRecipient");
        vm.prank(bob);
        IERC7579Account(smartAccount).execute(
            ExecLib.encodeSimpleSingle(),
            ExecLib.encodeSingle(
                address(MainnetAddresses.USDC),
                0,
                abi.encodeWithSelector(IERC20.transfer.selector, recipient, 50e6)
            )
        );
        assertEq(MainnetAddresses.USDC.balanceOf(recipient), 50e6, "Path C: bob can execute transfers");

        emit log_named_string("=== PRODUCTION SCA (OLD VALIDATOR 0x845A) ===", "");
        emit log_named_string("Path A: changeRootValidator(same)", "NO-OP - onInstall skipped");
        emit log_named_string("Path B: installModule(same)", "REVERTS - AlreadyInitialized");
        emit log_named_string("Path C: changeRootValidator(new)", "WORKS - fresh storage");
    }

    // ========================================================================
    // Test 11: New SCA with new ECDSAValidator (v3.3 bytecode, no
    //          AlreadyInitialized guard). Change ownership WITHOUT deploying
    //          a second validator -- reuse the same validator instance.
    //
    //   changeRootValidator(same validator) on v3.3 validator:
    //   Validator IS already installed => Kernel skips _installValidation
    //   => onInstall never called => owner NOT updated => NO-OP
    //
    //   Conclusion: Even with v3.3 ECDSAValidator, changeRootValidator with
    //               the same validator address does NOT update ownership.
    // ========================================================================

    function test_newSCA_ownershipTransfer_sameValidator() external {
        // Deploy fresh ECDSAValidator (v3.3 bytecode via vm.etch, clean storage)
        address validatorAddr = makeAddr("ecdsaValidatorV3_3");
        vm.etch(validatorAddr, address(Addresses.ECDSA_VALIDATOR).code);
        IECDSAValidator validator = IECDSAValidator(validatorAddr);
        ValidationId validatorId = ValidatorLib.validatorToIdentifier(IValidator(validatorAddr));

        // Deploy NEW SCA with this validator as root + alice as owner
        bytes memory initData = abi.encodeWithSelector(
            IKernel.initialize.selector,
            validatorId,
            address(0),
            abi.encodePacked(alice),
            hex"",
            new bytes[](0)
        );
        address newSCA = Addresses.KERNEL_FACTORY.createAccount(initData, bytes32(0));
        assertGt(newSCA.code.length, 0, "SCA should be deployed");
        assertEq(validator.ecdsaValidatorStorage(newSCA), alice, "Alice is initial owner");

        // Try to change ownership using the SAME validator (no new deployment)
        address newOwner = makeAddr("newOwner");
        vm.prank(alice);
        IKernel(newSCA).changeRootValidator(
            validatorId, // same validator, already installed as root
            address(0),
            abi.encodePacked(newOwner),
            hex""
        );

        // Validator is already installed => Kernel skips _installValidation
        // => onInstall is NOT called => owner remains alice
        assertEq(
            validator.ecdsaValidatorStorage(newSCA),
            alice,
            "Owner unchanged - changeRootValidator skips onInstall for already-installed validator"
        );

        // alice still has access
        vm.prank(alice);
        IERC7579Account(newSCA).execute(ExecLib.encodeSimpleSingle(), ExecLib.encodeSingle(address(0xBEEF), 0, ""));

        emit log_named_string("=== NEW SCA + SAME VALIDATOR ===", "");
        emit log_named_string("changeRootValidator(same)", "NO-OP - owner unchanged");
    }

    // ========================================================================
    // Test 12: New SCA with new ECDSAValidator (v3.3 bytecode).
    //          Change ownership by deploying a SECOND new validator and
    //          using changeRootValidator to swap root.
    //
    //   changeRootValidator(different validator) => Kernel sees new validator
    //   is NOT installed => calls _installValidation => onInstall(newOwner)
    //   => ownership transferred successfully
    //
    //   Conclusion: To transfer SCA ownership, you MUST deploy a new
    //               ECDSAValidator instance. Same-validator path is always a no-op.
    // ========================================================================

    function test_newSCA_ownershipTransfer_newValidator() external {
        // Deploy fresh ECDSAValidator #1 (initial root)
        address validator1Addr = makeAddr("ecdsaValidator1");
        vm.etch(validator1Addr, address(Addresses.ECDSA_VALIDATOR).code);
        IECDSAValidator validator1 = IECDSAValidator(validator1Addr);
        ValidationId validator1Id = ValidatorLib.validatorToIdentifier(IValidator(validator1Addr));

        // Deploy NEW SCA with validator1 as root + alice as owner
        bytes memory initData = abi.encodeWithSelector(
            IKernel.initialize.selector,
            validator1Id,
            address(0),
            abi.encodePacked(alice),
            hex"",
            new bytes[](0)
        );
        address newSCA = Addresses.KERNEL_FACTORY.createAccount(initData, bytes32(0));
        assertGt(newSCA.code.length, 0, "SCA should be deployed");
        assertEq(validator1.ecdsaValidatorStorage(newSCA), alice, "Alice is initial owner via validator1");

        // Deploy fresh ECDSAValidator #2 (for new owner)
        address newOwner = makeAddr("newOwner");
        address validator2Addr = makeAddr("ecdsaValidator2");
        vm.etch(validator2Addr, address(Addresses.ECDSA_VALIDATOR).code);
        IECDSAValidator validator2 = IECDSAValidator(validator2Addr);
        ValidationId validator2Id = ValidatorLib.validatorToIdentifier(IValidator(validator2Addr));

        // Alice calls changeRootValidator => swap root to validator2 + newOwner
        vm.prank(alice);
        IKernel(newSCA).changeRootValidator(validator2Id, address(0), abi.encodePacked(newOwner), hex"");

        // newOwner is stored in validator2
        assertEq(validator2.ecdsaValidatorStorage(newSCA), newOwner, "newOwner is owner via validator2");

        // Alice can no longer call execute (root changed to validator2)
        vm.prank(alice);
        vm.expectRevert();
        IERC7579Account(newSCA).execute(ExecLib.encodeSimpleSingle(), ExecLib.encodeSingle(address(0xBEEF), 0, ""));

        // newOwner CAN call execute via new root validator
        deal(address(MainnetAddresses.USDC), newSCA, 100e6);
        address recipient = makeAddr("transferRecipient");
        vm.prank(newOwner);
        IERC7579Account(newSCA).execute(
            ExecLib.encodeSimpleSingle(),
            ExecLib.encodeSingle(
                address(MainnetAddresses.USDC),
                0,
                abi.encodeWithSelector(IERC20.transfer.selector, recipient, 50e6)
            )
        );
        assertEq(MainnetAddresses.USDC.balanceOf(recipient), 50e6, "newOwner can execute transfers");

        emit log_named_string("=== NEW SCA + NEW VALIDATOR ===", "");
        emit log_named_address("Old owner (alice)    ", alice);
        emit log_named_address("New owner            ", newOwner);
        emit log_named_address("Validator1 (old root)", validator1Addr);
        emit log_named_address("Validator2 (new root)", validator2Addr);
        emit log_named_address("SCA                  ", newSCA);
    }
}

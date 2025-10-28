// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {MessageHashUtils} from "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ExecLib} from "kernel/utils/ExecLib.sol";
import {IERC7579Account} from "kernel/interfaces/IERC7579Account.sol";
import {IKernelFactory} from "src/interfaces/external/IKernel.sol";
import {IKernel, IKernelFactory} from "src/interfaces/external/IKernel.sol";
import {Execution} from "kernel/utils/ExecLib.sol";
import {BaseAddresses} from "test/foundry/helpers/BaseAddresses.sol";
import {Addresses} from "test/foundry/helpers/Addresses.sol";
import {KernelHelper} from "test/foundry/helpers/KernelHelper.sol";
import {ERC7579Executor} from "src/executors/ERC7579Executor.sol";

contract ERC7579ExecutorMock is ERC7579Executor {
    function executeOnBehalf(address smartAccount_, Execution[] memory executions_) public {
        _executeOnBehalf(smartAccount_, executions_);
    }

    function executeOnBehalf(address smartAccount_, Execution memory execution_) public {
        _executeOnBehalf(smartAccount_, execution_);
    }
}

contract ERC7579Executor_Test is Test {
    using MessageHashUtils for bytes32;

    IERC20 public constant WETH = BaseAddresses.WETH;
    uint256 constant DEPOSIT_AMOUNT = 100e18;

    ERC7579ExecutorMock executor;

    address alice;
    uint256 alicePrivKey;

    address bob;

    function setUp() public {
        vm.createSelectFork(vm.envString("BASE_FORK_NODE_URL"), vm.envUint("BASE_FORK_BLOCK_NUMBER"));

        (alice, alicePrivKey) = makeAddrAndKey("alice");
        bob = makeAddr("bob");

        executor = new ERC7579ExecutorMock();

        vm.signAndAttachDelegation(address(Addresses.KERNEL), alicePrivKey);

        KernelHelper kernelHelper = new KernelHelper();

        vm.startPrank(alice);
        IERC7579Account(alice).execute(
            ExecLib.encodeSimpleSingle(),
            ExecLib.encodeSingle(alice, 0, kernelHelper.getInstallModuleCallData(address(executor)))
        );
        vm.stopPrank();
    }

    function test_executeSimpleOnBehalf() external {
        // given
        uint256 _amount = 100e18;
        deal(address(WETH), alice, _amount);
        assertEq(IERC20(WETH).balanceOf(bob), 0);

        // when
        Execution memory execution_ = Execution({
            target: address(WETH),
            value: 0,
            callData: abi.encodeWithSelector(IERC20.transfer.selector, bob, _amount)
        });
        executor.executeOnBehalf(alice, execution_);

        // then
        assertEq(IERC20(WETH).balanceOf(alice), 0);
        assertEq(IERC20(WETH).balanceOf(bob), _amount);
    }

    function test_executeBatchOnBehalf() external {
        // given
        uint256 _amount = 100e18;
        deal(address(WETH), alice, _amount);
        assertEq(IERC20(WETH).balanceOf(bob), 0);

        // when
        Execution memory _transferHalf = Execution({
            target: address(WETH),
            value: 0,
            callData: abi.encodeWithSelector(IERC20.transfer.selector, bob, _amount / 2)
        });

        Execution[] memory _transferAll = new Execution[](2);
        _transferAll[0] = _transferHalf;
        _transferAll[1] = _transferHalf;

        executor.executeOnBehalf(alice, _transferAll);

        // then
        assertEq(IERC20(WETH).balanceOf(alice), 0);
        assertEq(IERC20(WETH).balanceOf(bob), _amount);
    }

    function test_revert_executeSimpleOnBehalf() external {
        // given
        uint256 _amount = 100e18;
        deal(address(WETH), alice, _amount);
        assertEq(IERC20(WETH).balanceOf(bob), 0);

        // when
        Execution memory execution_ = Execution({
            target: address(WETH),
            value: 0,
            callData: abi.encodeWithSelector(IERC20.transfer.selector, bob, _amount * 2)
        });

        vm.expectRevert();
        executor.executeOnBehalf(alice, execution_);
    }

    function test_revert_executeBatchOnBehalf() external {
        // given
        uint256 _amount = 100e18;
        deal(address(WETH), alice, _amount);
        assertEq(IERC20(WETH).balanceOf(bob), 0);

        // when
        Execution memory _transferHalf = Execution({
            target: address(WETH),
            value: 0,
            callData: abi.encodeWithSelector(IERC20.transfer.selector, bob, _amount / 2)
        });

        Execution[] memory _transferAll = new Execution[](3);
        _transferAll[0] = _transferHalf;
        _transferAll[1] = _transferHalf;
        _transferAll[2] = _transferHalf;

        vm.expectRevert();
        executor.executeOnBehalf(alice, _transferAll);
    }
}

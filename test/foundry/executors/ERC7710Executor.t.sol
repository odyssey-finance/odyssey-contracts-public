// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {MessageHashUtils} from "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ExecLib} from "kernel/utils/ExecLib.sol";
import {IKernelFactory} from "src/interfaces/external/IKernel.sol";
import {IKernel, IKernelFactory} from "src/interfaces/external/IKernel.sol";
import {IDelegationManager} from "src/interfaces/external/IMetaMask.sol";
import {Execution} from "kernel/utils/ExecLib.sol";
import {Delegation, Caveat} from "src/dependencies/delegation-framework/utils/Types.sol";
import {BaseAddresses} from "test/foundry/helpers/BaseAddresses.sol";
import {Addresses} from "test/foundry/helpers/Addresses.sol";
import {DeleGatorHelper} from "test/foundry/helpers/DeleGatorHelper.sol";
import {ERC7710Executor} from "src/executors/ERC7710Executor.sol";

contract ERC7710ExecutorMock is ERC7710Executor {
    constructor(address delegationManager_) ERC7710Executor(delegationManager_) {}

    function executeOnBehalf(address smartAccount_, Execution[] memory executions_) public {
        _executeOnBehalf(smartAccount_, executions_);
    }

    function executeOnBehalf(address smartAccount_, Execution memory execution_) public {
        _executeOnBehalf(smartAccount_, execution_);
    }
}

contract ERC7710Executor_Test is Test {
    using MessageHashUtils for bytes32;

    IERC20 public constant WETH = BaseAddresses.WETH;
    uint256 constant DEPOSIT_AMOUNT = 100e18;
    IDelegationManager DELEGATION_MANAGER = Addresses.DELEGATION_MANAGER;

    ERC7710ExecutorMock executor;

    address alice;
    uint256 alicePrivKey;

    address bob;

    function setUp() public {
        vm.createSelectFork(vm.envString("BASE_FORK_NODE_URL"), vm.envUint("BASE_FORK_BLOCK_NUMBER"));

        (alice, alicePrivKey) = makeAddrAndKey("alice");
        bob = makeAddr("bob");

        vm.signAndAttachDelegation(Addresses.METAMASK_DELEGATOR_IMPL, alicePrivKey);

        executor = new ERC7710ExecutorMock(address(DELEGATION_MANAGER));

        // authorizes the executor to execute on behalf of alice
        Delegation memory delegation_ = Delegation({
            delegate: address(executor),
            delegator: alice,
            authority: DELEGATION_MANAGER.ROOT_AUTHORITY(),
            caveats: new Caveat[](0),
            salt: 0,
            signature: hex""
        });

        DeleGatorHelper deleGatorHelper = new DeleGatorHelper();
        delegation_ = deleGatorHelper.signDelegation(alicePrivKey, delegation_);

        vm.prank(address(alice));
        executor.authorize(delegation_);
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

    function test_revoke() external {
        // given
        uint256 _amount = 100e18;
        deal(address(WETH), alice, _amount);
        assertEq(IERC20(WETH).balanceOf(bob), 0);

        // when
        vm.prank(alice);
        executor.revoke();

        // then
        Execution memory execution_ = Execution({
            target: address(WETH),
            value: 0,
            callData: abi.encodeWithSelector(IERC20.transfer.selector, bob, _amount * 2)
        });

        vm.expectRevert();
        executor.executeOnBehalf(alice, execution_);
    }
}

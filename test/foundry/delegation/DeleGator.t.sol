// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeCast} from "@openzeppelin/contracts/utils/math/SafeCast.sol";
import {MessageHashUtils} from "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {MessageHashUtils} from "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";
import {ExecLib, Execution} from "kernel/utils/ExecLib.sol";
import {IERC7579Account} from "kernel/interfaces/IERC7579Account.sol";
import {BaseAddresses} from "test/foundry/helpers/BaseAddresses.sol";
import {Addresses} from "test/foundry/helpers/Addresses.sol";

interface IDeleGator is IERC7579Account {
    function execute(Execution calldata _execution) external payable;
}

contract DeleGator_Test is Test {
    using MessageHashUtils for bytes32;
    using SafeCast for uint256;

    address constant EOA = 0x4A63437F821aD378F5B70bddD81537274566643e; // MM account that already converted to Smart Account at block 30864845
    IERC20 constant USDC = BaseAddresses.USDC;
    uint256 constant TRANSFER_AMOUNT = 0.0001e6;

    address alice;
    uint256 alicePrivKey;
    address bob;

    function setUp() public {
        vm.createSelectFork(vm.envString("BASE_FORK_NODE_URL"), vm.envUint("BASE_FORK_BLOCK_NUMBER"));

        (alice, alicePrivKey) = makeAddrAndKey("alice");
        (bob) = makeAddr("bob");
    }

    function test_batch_tx() public {
        // given
        deal(address(USDC), alice, 100e6);
        vm.signAndAttachDelegation(Addresses.METAMASK_DELEGATOR_IMPL, alicePrivKey);
        assertGt(alice.code.length, 0, "no code written to Alice");

        // when
        Execution memory _once = Execution({
            target: address(USDC),
            value: 0,
            callData: abi.encodeWithSelector(IERC20.transfer.selector, bob, TRANSFER_AMOUNT)
        });

        Execution[] memory _twice = new Execution[](2);
        _twice[0] = _once;
        _twice[1] = _once;

        vm.startPrank(alice);
        IDeleGator(alice).execute(_once);
        IDeleGator(alice).execute(ExecLib.encodeSimpleBatch(), ExecLib.encodeBatch(_twice));
        vm.stopPrank();

        // then
        assertEq(IERC20(USDC).balanceOf(bob), TRANSFER_AMOUNT * 3, "Bob should receive 3 transfers of USDC");
    }

    function test_batch_using_real_smart_account() public {
        // given
        assertGt(EOA.code.length, 0, "No delegation found on fork, try another block number");
        uint256 _before = IERC20(USDC).balanceOf(EOA);

        // when
        Execution memory _once = Execution({
            target: address(USDC),
            value: 0,
            callData: abi.encodeWithSelector(IERC20.transfer.selector, bob, TRANSFER_AMOUNT)
        });

        Execution[] memory _twice = new Execution[](2);
        _twice[0] = _once;
        _twice[1] = _once;

        vm.startPrank(EOA);
        IDeleGator(EOA).execute(ExecLib.encodeSimpleBatch(), ExecLib.encodeBatch(_twice));
        IDeleGator(EOA).execute(_once);
        vm.stopPrank();

        // then
        uint256 _after = IERC20(USDC).balanceOf(EOA);
        uint256 _expected = TRANSFER_AMOUNT * 3;
        assertEq(IERC20(USDC).balanceOf(bob), _expected, "Bob should receive 3 transfers of USDC");
        assertEq(_before - _after, _expected, "Sender should have sent 3 transfers of USDC");
    }
}

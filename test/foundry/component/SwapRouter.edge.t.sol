// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {SwapRouter, IERC20} from "src/components/SwapRouter.sol";
import {MockERC20, MockVault, MockDex} from "./SwapRouter.t.sol";

// ── extra mocks ──────────────────────────────────────────────────────────────

/// Strict OZ ERC20 (rejects zero receiver / zero spender).
contract OZToken is ERC20 {
    constructor() ERC20("OZ", "OZ") {}

    function mint(address to, uint256 amt) external {
        _mint(to, amt);
    }
}

/// Takes a 1% fee on every transfer.
contract FeeToken {
    mapping(address => uint256) public balanceOf;

    function mint(address to, uint256 amt) external {
        balanceOf[to] += amt;
    }

    function transfer(address to, uint256 a) external returns (bool) {
        balanceOf[msg.sender] -= a;
        balanceOf[to] += a - a / 100;
        return true;
    }
}

/// USDT-like: approve/transfer return nothing; approve reverts on non-zero -> non-zero.
contract UsdtLikeToken {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    function mint(address to, uint256 amt) external {
        balanceOf[to] += amt;
    }

    function approve(address s, uint256 a) external {
        require(a == 0 || allowance[msg.sender][s] == 0, "USDT: non-zero approve");
        allowance[msg.sender][s] = a;
    }

    function transfer(address to, uint256 a) external {
        balanceOf[msg.sender] -= a;
        balanceOf[to] += a;
    }
}

contract MockWETH {
    mapping(address => uint256) public balanceOf;

    function deposit() external payable {
        balanceOf[msg.sender] += msg.value;
    }

    function withdraw(uint256 a) external {
        balanceOf[msg.sender] -= a;
        payable(msg.sender).transfer(a);
    }

    function transfer(address to, uint256 a) external returns (bool) {
        balanceOf[msg.sender] -= a;
        balanceOf[to] += a;
        return true;
    }
}

/// Records the allowance its caller granted it, and ETH received.
contract SpyTarget {
    uint256 public seenAllowance;
    uint256 public received;

    function peek(address token) external {
        seenAllowance = IERC20(token).allowance(msg.sender, address(this));
    }

    function pay() external payable {
        received += msg.value;
    }
}

contract RevertingTarget {
    error Boom(uint256 code);

    function boom() external payable {
        revert Boom(42);
    }
}

/// Stateless delegatecall adapter: redeems from the executor's own context.
contract MockAdapter {
    function redeem(MockVault vault, uint256 shares) external payable {
        vault.withdraw(shares);
    }

    function redeemNonPayable(MockVault vault, uint256 shares) external {
        vault.withdraw(shares);
    }
}

/// Allowlisted-but-malicious adapter: overwrites the executor's `_owner` slot.
contract EvilAdapter {
    function pwn(address newOwner) external {
        assembly {
            sstore(1, newOwner)
        }
    }
}

contract RejectEth {}

// ── edge-case suite ──────────────────────────────────────────────────────────

contract SwapRouterEdgeTest is Test {
    SwapRouter exec;
    MockERC20 vaUSDC;
    MockERC20 usdc;
    MockERC20 usdt;
    MockVault vault;
    MockDex dex;
    SpyTarget spy;

    address owner = address(this);
    address user = address(0xA11CE);
    address receiver = address(0xBEEF);
    address attacker = address(0xBAD);

    uint256 constant AMOUNT_IN = 100e18;
    uint256 constant USDC_OUT = 105e18; // AMOUNT_IN * 1.05

    function setUp() public {
        exec = new SwapRouter(owner);
        vaUSDC = new MockERC20("vaUSDC");
        usdc = new MockERC20("USDC");
        usdt = new MockERC20("USDT");
        vault = new MockVault(vaUSDC, usdc, 1.05e18);
        dex = new MockDex();
        spy = new SpyTarget();

        usdc.mint(address(vault), 1_000_000e18);
        usdt.mint(address(dex), 1_000_000e18);
        vaUSDC.mint(user, 1_000e18);
        vm.deal(user, 100 ether);
    }

    // ── helpers ──

    function _call(address target, bytes memory data) internal pure returns (SwapRouter.Call memory c) {
        c.target = target;
        c.data = data;
    }

    function _withdraw(uint256 shares) internal view returns (SwapRouter.Call memory) {
        return _call(address(vault), abi.encodeCall(MockVault.withdraw, (shares)));
    }

    function _swap(address tokenIn, uint256 amountIn, address tokenOut, uint256 amountOut)
        internal
        view
        returns (SwapRouter.Call memory c)
    {
        c = _call(
            address(dex),
            abi.encodeCall(MockDex.swap, (MockERC20(tokenIn), amountIn, MockERC20(tokenOut), amountOut, address(exec)))
        );
        c.approveToken = tokenIn;
        c.approveSpender = address(dex);
        c.approveAmount = amountIn;
    }

    function _one(SwapRouter.Call memory c) internal pure returns (SwapRouter.Call[] memory a) {
        a = new SwapRouter.Call[](1);
        a[0] = c;
    }

    function _two(SwapRouter.Call memory c0, SwapRouter.Call memory c1)
        internal
        pure
        returns (SwapRouter.Call[] memory a)
    {
        a = new SwapRouter.Call[](2);
        a[0] = c0;
        a[1] = c1;
    }

    function _none() internal pure returns (SwapRouter.Call[] memory) {
        return new SwapRouter.Call[](0);
    }

    function _route(
        address tokenIn,
        uint256 amountIn,
        address tokenOut,
        uint256 minOut,
        SwapRouter.Call[] memory calls
    ) internal view returns (SwapRouter.Route memory r) {
        r.tokenIn = IERC20(tokenIn);
        r.amountIn = amountIn;
        r.tokenOut = IERC20(tokenOut);
        r.minOut = minOut;
        r.receiver = receiver;
        r.refundTo = user;
        r.calls = calls;
        r.sweep = new address[](0);
    }

    /// Standard vaUSDC -> USDC redeem route of `shares`.
    function _redeemRoute(uint256 shares, uint256 minOut) internal view returns (SwapRouter.Route memory) {
        return _route(address(vaUSDC), AMOUNT_IN, address(usdc), minOut, _one(_withdraw(shares)));
    }

    function _push(MockERC20 t, uint256 amt) internal {
        vm.prank(user);
        t.transfer(address(exec), amt);
    }

    function _exec(SwapRouter.Route memory r) internal returns (uint256) {
        vm.prank(user);
        return exec.execute(r);
    }

    function _execValue(SwapRouter.Route memory r, uint256 v) internal returns (uint256) {
        vm.prank(user);
        return exec.execute{value: v}(r);
    }

    // ═════════════════════════ 1. access control & admin ═════════════════════════

    function test_constructor_revertsOnZeroOwner() public {
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableInvalidOwner.selector, address(0)));
        new SwapRouter(address(0));
    }

    function test_setAllowedAdapter_revertsForNonOwner() public {
        vm.prank(attacker);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, attacker));
        exec.setAllowedAdapter(address(1), true);
    }

    function test_setAllowedAdapter_toggleAndEmit() public {
        address adapter = address(0xADA);
        assertFalse(exec.isAllowedAdapter(adapter));

        vm.expectEmit(true, false, false, true, address(exec));
        emit SwapRouter.AdapterAllowed(adapter, true);
        exec.setAllowedAdapter(adapter, true);
        assertTrue(exec.isAllowedAdapter(adapter));

        vm.expectEmit(true, false, false, true, address(exec));
        emit SwapRouter.AdapterAllowed(adapter, false);
        exec.setAllowedAdapter(adapter, false);
        assertFalse(exec.isAllowedAdapter(adapter));
    }

    function test_transferOwnership_newOwnerControlsAllowlist() public {
        address newOwner = address(0x0123);
        exec.transferOwnership(newOwner);

        // Two-step: ownership does not move until the pending owner accepts.
        assertEq(exec.owner(), owner);
        assertEq(exec.pendingOwner(), newOwner);
        vm.prank(newOwner);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, newOwner));
        exec.setAllowedAdapter(address(0xADA), true);

        vm.prank(attacker);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, attacker));
        exec.acceptOwnership();

        vm.prank(newOwner);
        exec.acceptOwnership();
        assertEq(exec.owner(), newOwner);
        assertEq(exec.pendingOwner(), address(0));

        vm.prank(newOwner);
        exec.setAllowedAdapter(address(0xADA), true);
        assertTrue(exec.isAllowedAdapter(address(0xADA)));

        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, owner));
        exec.setAllowedAdapter(address(0xADA), false);
    }

    // ═════════════════════════ 2. input funding ═════════════════════════

    function test_zeroAmountIn_noCalls_returnsZero() public {
        SwapRouter.Route memory r = _route(address(vaUSDC), 0, address(usdc), 0, _none());
        assertEq(_exec(r), 0);
        assertEq(usdc.balanceOf(receiver), 0);
    }

    function test_overfunded_surplusRefunded() public {
        _push(vaUSDC, 150e18);
        uint256 userBefore = vaUSDC.balanceOf(user);

        assertEq(_exec(_redeemRoute(AMOUNT_IN, USDC_OUT)), USDC_OUT);
        assertEq(vaUSDC.balanceOf(user) - userBefore, 50e18, "surplus refunded");
        assertEq(vaUSDC.balanceOf(address(exec)), 0);
    }

    function test_partialConsumption_leftoverInputRefunded() public {
        _push(vaUSDC, AMOUNT_IN);
        uint256 userBefore = vaUSDC.balanceOf(user);

        // route only redeems 60 of the 100 pushed
        uint256 out = _exec(_redeemRoute(60e18, 0));
        assertEq(out, 63e18);
        assertEq(vaUSDC.balanceOf(user) - userBefore, 40e18, "unconsumed input refunded");
        assertEq(vaUSDC.balanceOf(address(exec)), 0);
    }

    function test_feeOnTransferInput_revertsInsufficientInput() public {
        FeeToken fot = new FeeToken();
        fot.mint(user, AMOUNT_IN);
        vm.prank(user);
        fot.transfer(address(exec), AMOUNT_IN); // executor receives 99

        SwapRouter.Route memory r = _route(address(fot), AMOUNT_IN, address(usdc), 0, _none());
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(SwapRouter.InsufficientInput.selector, 99e18, AMOUNT_IN));
        exec.execute(r);
    }

    /// [finding] Input pushed in a separate tx can be claimed by anyone via the tokenIn dust refund.
    function test_finding_standingTokenIn_claimableByThirdParty() public {
        _push(vaUSDC, AMOUNT_IN); // tx A: user pushes but does not execute atomically

        SwapRouter.Route memory r = _route(address(vaUSDC), 0, address(usdc), 0, _none());
        r.receiver = attacker;
        r.refundTo = attacker;
        vm.prank(attacker);
        exec.execute(r);

        assertEq(vaUSDC.balanceOf(attacker), AMOUNT_IN, "attacker took the user's pushed input");
    }

    /// [finding] Any token balance held by the executor can be drained by listing it in `sweep`.
    function test_finding_standingBalance_drainableViaSweep() public {
        usdt.mint(address(exec), 7e18);

        SwapRouter.Route memory r = _route(address(vaUSDC), 0, address(usdc), 0, _none());
        r.refundTo = attacker;
        r.sweep = new address[](1);
        r.sweep[0] = address(usdt);
        vm.prank(attacker);
        exec.execute(r);

        assertEq(usdt.balanceOf(attacker), 7e18);
    }

    // ═════════════════════════ 3. output & boundary ═════════════════════════

    function test_minOutZero_zeroProduced_succeeds() public {
        SwapRouter.Route memory r = _route(
            address(vaUSDC),
            0,
            address(usdc),
            0,
            _one(_call(address(usdc), abi.encodeCall(IERC20.balanceOf, (address(exec)))))
        );
        assertEq(_exec(r), 0);
        assertEq(usdc.balanceOf(receiver), 0);
    }

    function test_boundary_outEqualsMinOut_passes() public {
        _push(vaUSDC, AMOUNT_IN);
        assertEq(_exec(_redeemRoute(AMOUNT_IN, USDC_OUT)), USDC_OUT);
    }

    function test_boundary_outOneBelowMinOut_reverts() public {
        _push(vaUSDC, AMOUNT_IN);
        SwapRouter.Route memory r = _redeemRoute(AMOUNT_IN, USDC_OUT + 1);
        vm.prank(user);
        vm.expectRevert(
            abi.encodeWithSelector(SwapRouter.InsufficientOutput.selector, USDC_OUT, USDC_OUT + 1)
        );
        exec.execute(r);
    }

    function test_preHeldTokenOut_excludedFromAmountOut() public {
        usdc.mint(address(exec), 7e18);
        _push(vaUSDC, AMOUNT_IN);

        assertEq(_exec(_redeemRoute(AMOUNT_IN, USDC_OUT)), USDC_OUT);
        assertEq(usdc.balanceOf(receiver), USDC_OUT);
        assertEq(usdc.balanceOf(address(exec)), 7e18, "pre-held tokenOut untouched");
    }

    function test_stepSpendsPreHeldTokenOut_underflowPanics() public {
        usdc.mint(address(exec), 7e18);
        SwapRouter.Route memory r = _route(
            address(vaUSDC),
            0,
            address(usdc),
            0,
            _one(_call(address(usdc), abi.encodeCall(IERC20.transfer, (attacker, 7e18))))
        );
        vm.prank(user);
        vm.expectRevert(stdError.arithmeticError);
        exec.execute(r);
    }

    function test_tokenInEqualsTokenOut_noCalls_allInputRefunded() public {
        usdc.mint(address(exec), AMOUNT_IN);

        SwapRouter.Route memory r = _route(address(usdc), AMOUNT_IN, address(usdc), 0, _none());
        assertEq(_exec(r), 0, "amountOut is a delta, input does not count");
        assertEq(usdc.balanceOf(receiver), 0);
        assertEq(usdc.balanceOf(user), AMOUNT_IN, "whole input refunded as dust");
    }

    function test_tokenInEqualsTokenOut_onlyNetGainIsOutput() public {
        usdc.mint(address(exec), AMOUNT_IN);
        usdc.mint(address(dex), 1_000e18);

        // dex pulls 50 USDC and returns 60 USDC: net +10
        SwapRouter.Route memory r = _route(
            address(usdc), AMOUNT_IN, address(usdc), 10e18, _one(_swap(address(usdc), 50e18, address(usdc), 60e18))
        );
        assertEq(_exec(r), 10e18);
        assertEq(usdc.balanceOf(receiver), 10e18);
        assertEq(usdc.balanceOf(user), AMOUNT_IN, "remaining balance refunded as tokenIn dust");
    }

    function test_receiverZero_reverts() public {
        _push(vaUSDC, AMOUNT_IN);
        SwapRouter.Route memory r = _redeemRoute(AMOUNT_IN, USDC_OUT);
        r.receiver = address(0);
        vm.prank(user);
        vm.expectRevert(SwapRouter.InvalidReceiver.selector);
        exec.execute(r);
    }

    function test_receiverIsExecutor_reverts() public {
        _push(vaUSDC, AMOUNT_IN);
        SwapRouter.Route memory r = _redeemRoute(AMOUNT_IN, USDC_OUT);
        r.receiver = address(exec);
        vm.prank(user);
        vm.expectRevert(SwapRouter.InvalidReceiver.selector);
        exec.execute(r);
    }

    function test_receiverEqualsRefundTo_getsOutputAndDust() public {
        _push(vaUSDC, AMOUNT_IN);
        uint256 vaBefore = vaUSDC.balanceOf(user);
        SwapRouter.Route memory r = _redeemRoute(60e18, 0);
        r.receiver = user;
        _exec(r);
        assertEq(usdc.balanceOf(user), 63e18);
        assertEq(vaUSDC.balanceOf(user) - vaBefore, 40e18);
    }

    function test_event_reportsDeclaredAmountInNotConsumed() public {
        _push(vaUSDC, AMOUNT_IN);
        vm.expectEmit(true, true, false, true, address(exec));
        emit SwapRouter.RouteExecuted(address(vaUSDC), address(usdc), AMOUNT_IN, 63e18);
        _exec(_redeemRoute(60e18, 0)); // only 60 consumed
    }

    // ═════════════════════════ 4. per-step checks ═════════════════════════

    function test_stepCheck_zeroCheckTokenSkipsCheck() public {
        _push(vaUSDC, AMOUNT_IN);
        SwapRouter.Call memory c = _withdraw(AMOUNT_IN);
        c.checkMinOut = type(uint256).max; // ignored: checkToken == 0
        _exec(_route(address(vaUSDC), AMOUNT_IN, address(usdc), 0, _one(c)));
    }

    function test_stepCheck_exactPassesOneBelowFails() public {
        _push(vaUSDC, AMOUNT_IN);
        SwapRouter.Call memory c = _withdraw(AMOUNT_IN);
        c.checkToken = address(usdc);
        c.checkMinOut = USDC_OUT + 1;
        SwapRouter.Route memory r = _route(address(vaUSDC), AMOUNT_IN, address(usdc), 0, _one(c));

        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(SwapRouter.StepCheckFailed.selector, 0));
        exec.execute(r);

        r.calls[0].checkMinOut = USDC_OUT;
        assertEq(_exec(r), USDC_OUT);
    }

    function test_stepCheck_reportsFailingIndex() public {
        _push(vaUSDC, AMOUNT_IN);

        SwapRouter.Call memory c0 = _withdraw(AMOUNT_IN);
        c0.checkToken = address(usdc);
        c0.checkMinOut = USDC_OUT;

        SwapRouter.Call memory c1 = _swap(address(usdc), USDC_OUT, address(usdt), 104e18);
        c1.checkToken = address(usdt);
        c1.checkMinOut = 104e18 + 1; // fails here

        SwapRouter.Call[] memory calls = new SwapRouter.Call[](3);
        calls[0] = c0;
        calls[1] = c1;
        calls[2] = _call(address(usdt), abi.encodeCall(IERC20.balanceOf, (address(exec))));

        SwapRouter.Route memory r = _route(address(vaUSDC), AMOUNT_IN, address(usdt), 0, calls);
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(SwapRouter.StepCheckFailed.selector, 1));
        exec.execute(r);
    }

    function test_stepCheck_decreasingBalance_revertsStepCheckFailed() public {
        _push(vaUSDC, AMOUNT_IN);
        SwapRouter.Call memory c1 = _swap(address(usdc), USDC_OUT, address(usdt), 104e18);
        c1.checkToken = address(usdc); // the token this step CONSUMES

        SwapRouter.Route memory r =
            _route(address(vaUSDC), AMOUNT_IN, address(usdt), 0, _two(_withdraw(AMOUNT_IN), c1));
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(SwapRouter.StepCheckFailed.selector, 1));
        exec.execute(r);
    }

    function test_stepCheck_untouchedToken() public {
        _push(vaUSDC, AMOUNT_IN);
        SwapRouter.Call memory c = _withdraw(AMOUNT_IN);
        c.checkToken = address(usdt); // not produced by this step
        SwapRouter.Route memory r = _route(address(vaUSDC), AMOUNT_IN, address(usdc), 0, _one(c));

        r.calls[0].checkMinOut = 1;
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(SwapRouter.StepCheckFailed.selector, 0));
        exec.execute(r);

        r.calls[0].checkMinOut = 0;
        _exec(r);
    }

    function test_stepCheck_codelessCheckToken_reverts() public {
        _push(vaUSDC, AMOUNT_IN);
        SwapRouter.Call memory c = _withdraw(AMOUNT_IN);
        c.checkToken = makeAddr("eoa");
        SwapRouter.Route memory r = _route(address(vaUSDC), AMOUNT_IN, address(usdc), 0, _one(c));
        vm.prank(user);
        vm.expectRevert();
        exec.execute(r);
    }

    // ═════════════════════════ 5. approvals ═════════════════════════

    function test_approval_liveDuringCallResetAfter() public {
        SwapRouter.Call memory c = _call(address(spy), abi.encodeCall(SpyTarget.peek, (address(usdc))));
        c.approveToken = address(usdc);
        c.approveSpender = address(spy);
        c.approveAmount = 123;

        _exec(_route(address(vaUSDC), 0, address(usdc), 0, _one(c)));
        assertEq(spy.seenAllowance(), 123, "allowance live during call");
        assertEq(usdc.allowance(address(exec), address(spy)), 0, "allowance reset after call");
    }

    function test_approval_usdtLike_consecutiveSteps() public {
        UsdtLikeToken t = new UsdtLikeToken();
        SwapRouter.Call memory c = _call(address(spy), abi.encodeCall(SpyTarget.peek, (address(t))));
        c.approveToken = address(t);
        c.approveSpender = address(spy);
        c.approveAmount = 5;
        SwapRouter.Call memory c2 = c;
        c2.approveAmount = 9;

        _exec(_route(address(vaUSDC), 0, address(usdc), 0, _two(c, c2)));
        assertEq(spy.seenAllowance(), 9);
        assertEq(t.allowance(address(exec), address(spy)), 0);
    }

    function test_approval_zeroSpender_strictToken_reverts() public {
        OZToken oz = new OZToken();
        SwapRouter.Call memory c = _call(address(spy), abi.encodeCall(SpyTarget.peek, (address(oz))));
        c.approveToken = address(oz);
        c.approveAmount = 1;

        SwapRouter.Route memory r = _route(address(vaUSDC), 0, address(usdc), 0, _one(c));
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidSpender.selector, address(0)));
        exec.execute(r);
    }

    function test_approval_zeroApproveToken_noApprovalMade() public {
        SwapRouter.Call memory c = _call(address(spy), abi.encodeCall(SpyTarget.peek, (address(usdc))));
        c.approveSpender = address(spy);
        c.approveAmount = 123;

        _exec(_route(address(vaUSDC), 0, address(usdc), 0, _one(c)));
        assertEq(spy.seenAllowance(), 0);
    }

    function test_approval_partialPull_allowanceResetToZero() public {
        _push(vaUSDC, AMOUNT_IN);
        SwapRouter.Call memory c1 = _swap(address(usdc), 104e18, address(usdt), 104e18);
        c1.approveAmount = USDC_OUT; // dex only pulls 104 of 105

        _exec(_route(address(vaUSDC), AMOUNT_IN, address(usdt), 0, _two(_withdraw(AMOUNT_IN), c1)));
        assertEq(usdc.allowance(address(exec), address(dex)), 0);
    }

    // ═════════════════════════ 6. CALL path ═════════════════════════

    function test_call_customErrorBubbles() public {
        RevertingTarget rt = new RevertingTarget();
        SwapRouter.Route memory r = _route(
            address(vaUSDC), 0, address(usdc), 0, _one(_call(address(rt), abi.encodeCall(RevertingTarget.boom, ())))
        );
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(RevertingTarget.Boom.selector, 42));
        exec.execute(r);
    }

    function test_call_codelessTarget_withData_reverts() public {
        address eoa = makeAddr("eoa");
        SwapRouter.Route memory r =
            _route(address(vaUSDC), 0, address(usdc), 0, _one(_call(eoa, hex"deadbeef")));
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(Address.AddressEmptyCode.selector, eoa));
        exec.execute(r);
    }

    function test_call_codelessTarget_emptyData_reverts() public {
        address eoa = makeAddr("eoa");
        SwapRouter.Route memory r = _route(address(vaUSDC), 0, address(usdc), 0, _one(_call(eoa, "")));
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(Address.AddressEmptyCode.selector, eoa));
        exec.execute(r);
    }

    function test_call_valueFundedByMsgValue() public {
        SwapRouter.Call memory c = _call(address(spy), abi.encodeCall(SpyTarget.pay, ()));
        c.value = 1 ether;
        _execValue(_route(address(vaUSDC), 0, address(usdc), 0, _one(c)), 1 ether);
        assertEq(spy.received(), 1 ether);
        assertEq(address(exec).balance, 0);
    }

    function test_call_valueExceedsBalance_reverts() public {
        SwapRouter.Call memory c = _call(address(spy), abi.encodeCall(SpyTarget.pay, ()));
        c.value = 2 ether;
        SwapRouter.Route memory r = _route(address(vaUSDC), 0, address(usdc), 0, _one(c));
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(Address.AddressInsufficientBalance.selector, address(exec)));
        exec.execute{value: 1 ether}(r);
    }

    /// [spec] Standing ETH can't be spent by a route: the refund accounting underflows.
    function test_call_spendingStandingEth_reverts() public {
        vm.deal(address(exec), 1 ether);
        SwapRouter.Call memory c = _call(address(spy), abi.encodeCall(SpyTarget.pay, ()));
        c.value = 1 ether;
        SwapRouter.Route memory r = _route(address(vaUSDC), 0, address(usdc), 0, _one(c));
        vm.prank(attacker);
        vm.expectRevert(stdError.arithmeticError);
        exec.execute(r);
    }

    function test_call_userRouteLeaksInput_boundedByMinOut() public {
        _push(vaUSDC, AMOUNT_IN);
        SwapRouter.Route memory r = _route(
            address(vaUSDC),
            AMOUNT_IN,
            address(usdc),
            1,
            _one(_call(address(vaUSDC), abi.encodeCall(IERC20.transfer, (attacker, AMOUNT_IN))))
        );
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(SwapRouter.InsufficientOutput.selector, 0, 1));
        exec.execute(r);
    }

    /// [spec] Documents the NatSpec warning: an allowance granted to the executor is drainable by anyone.
    function test_call_standingAllowanceToExecutor_isDrainable() public {
        vm.prank(user);
        vaUSDC.approve(address(exec), type(uint256).max);

        SwapRouter.Route memory r = _route(
            address(vaUSDC),
            0,
            address(usdc),
            0,
            _one(_call(address(vaUSDC), abi.encodeCall(IERC20.transferFrom, (user, attacker, 1_000e18))))
        );
        vm.prank(attacker);
        exec.execute(r);
        assertEq(vaUSDC.balanceOf(attacker), 1_000e18);
    }

    // ═════════════════════════ 7. DELEGATECALL path ═════════════════════════

    function _adapterCall(address adapter, bytes memory data)
        internal
        pure
        returns (SwapRouter.Call memory c)
    {
        c = _call(adapter, data);
        c.isDelegateCall = true;
    }

    function test_delegate_notAllowlisted_reverts() public {
        MockAdapter a = new MockAdapter();
        SwapRouter.Route memory r = _route(
            address(vaUSDC),
            0,
            address(usdc),
            0,
            _one(_adapterCall(address(a), abi.encodeCall(MockAdapter.redeem, (vault, 0))))
        );
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(SwapRouter.AdapterNotAllowed.selector, address(a)));
        exec.execute(r);
    }

    function test_delegate_allowlisted_outputCounted() public {
        MockAdapter a = new MockAdapter();
        exec.setAllowedAdapter(address(a), true);
        _push(vaUSDC, AMOUNT_IN);

        SwapRouter.Route memory r = _route(
            address(vaUSDC),
            AMOUNT_IN,
            address(usdc),
            USDC_OUT,
            _one(_adapterCall(address(a), abi.encodeCall(MockAdapter.redeem, (vault, AMOUNT_IN))))
        );
        assertEq(_exec(r), USDC_OUT);
        assertEq(usdc.balanceOf(receiver), USDC_OUT);
    }

    function test_delegate_revokedAdapter_reverts() public {
        MockAdapter a = new MockAdapter();
        exec.setAllowedAdapter(address(a), true);
        exec.setAllowedAdapter(address(a), false);

        SwapRouter.Route memory r = _route(
            address(vaUSDC),
            0,
            address(usdc),
            0,
            _one(_adapterCall(address(a), abi.encodeCall(MockAdapter.redeem, (vault, 0))))
        );
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(SwapRouter.AdapterNotAllowed.selector, address(a)));
        exec.execute(r);
    }

    function test_delegate_revertBubbles() public {
        RevertingTarget rt = new RevertingTarget();
        exec.setAllowedAdapter(address(rt), true);
        SwapRouter.Route memory r = _route(
            address(vaUSDC),
            0,
            address(usdc),
            0,
            _one(_adapterCall(address(rt), abi.encodeCall(RevertingTarget.boom, ())))
        );
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(RevertingTarget.Boom.selector, 42));
        exec.execute(r);
    }

    /// [finding/spec] An allowlisted adapter runs in the executor's storage: it can take ownership.
    function test_delegate_allowlistedAdapter_canCorruptStorage() public {
        assertEq(address(uint160(uint256(vm.load(address(exec), bytes32(uint256(1)))))), owner, "slot 1 == _owner");

        EvilAdapter evil = new EvilAdapter();
        exec.setAllowedAdapter(address(evil), true);

        _exec(
            _route(
                address(vaUSDC),
                0,
                address(usdc),
                0,
                _one(_adapterCall(address(evil), abi.encodeCall(EvilAdapter.pwn, (attacker))))
            )
        );
        assertEq(exec.owner(), attacker);
    }

    function test_delegate_valueIgnored_ethRefunded() public {
        MockAdapter a = new MockAdapter();
        exec.setAllowedAdapter(address(a), true);

        SwapRouter.Call memory c = _adapterCall(address(a), abi.encodeCall(MockAdapter.redeem, (vault, 0)));
        c.value = 1 ether; // ignored on the delegatecall path

        uint256 ethBefore = user.balance;
        _execValue(_route(address(vaUSDC), 0, address(usdc), 0, _one(c)), 1 ether);
        assertEq(user.balance, ethBefore, "msg.value fully refunded");
        assertEq(address(exec).balance, 0);
    }

    function test_delegate_nonPayableAdapterWithMsgValue_reverts() public {
        MockAdapter a = new MockAdapter();
        exec.setAllowedAdapter(address(a), true);
        SwapRouter.Route memory r = _route(
            address(vaUSDC),
            0,
            address(usdc),
            0,
            _one(_adapterCall(address(a), abi.encodeCall(MockAdapter.redeemNonPayable, (vault, 0))))
        );
        vm.prank(user);
        vm.expectRevert(Address.FailedInnerCall.selector); // msg.value is preserved through delegatecall
        exec.execute{value: 1}(r);
    }

    // ═════════════════════════ 8. native ETH refund ═════════════════════════

    function test_eth_unspentMsgValue_fullyRefunded() public {
        uint256 before = user.balance;
        _execValue(_route(address(vaUSDC), 0, address(usdc), 0, _none()), 1 ether);
        assertEq(user.balance, before);
        assertEq(address(exec).balance, 0);
    }

    function test_eth_partiallySpent_remainderRefunded() public {
        SwapRouter.Call memory c = _call(address(spy), abi.encodeCall(SpyTarget.pay, ()));
        c.value = 0.3 ether;
        uint256 before = user.balance;
        _execValue(_route(address(vaUSDC), 0, address(usdc), 0, _one(c)), 1 ether);
        assertEq(before - user.balance, 0.3 ether);
    }

    function test_eth_producedMidRoute_refunded() public {
        MockWETH weth = new MockWETH();
        vm.startPrank(user);
        weth.deposit{value: 1 ether}();
        weth.transfer(address(exec), 1 ether);
        vm.stopPrank();

        uint256 before = user.balance;
        _exec(
            _route(
                address(weth),
                1 ether,
                address(usdc),
                0,
                _one(_call(address(weth), abi.encodeCall(MockWETH.withdraw, (1 ether))))
            )
        );
        assertEq(user.balance - before, 1 ether, "unwrapped ETH refunded");
    }

    function test_eth_standingBalanceUntouched() public {
        vm.deal(address(exec), 1 ether);
        uint256 before = user.balance;
        _execValue(_route(address(vaUSDC), 0, address(usdc), 0, _none()), 0.5 ether);
        assertEq(user.balance, before, "only own msg.value refunded");
        assertEq(address(exec).balance, 1 ether, "standing ETH untouched");
    }

    function test_eth_refundToRejectsEth_reverts() public {
        SwapRouter.Route memory r = _route(address(vaUSDC), 0, address(usdc), 0, _none());
        r.refundTo = address(new RejectEth());
        vm.prank(user);
        vm.expectRevert(Address.FailedInnerCall.selector);
        exec.execute{value: 1}(r);
    }

    function test_refundToZero_reverts() public {
        SwapRouter.Route memory r = _route(address(vaUSDC), 0, address(usdc), 0, _none());
        r.refundTo = address(0);
        vm.prank(user);
        vm.expectRevert(SwapRouter.InvalidRefundTo.selector);
        exec.execute{value: 1 ether}(r);
    }

    function test_refundToIsExecutor_reverts() public {
        SwapRouter.Route memory r = _route(address(vaUSDC), 0, address(usdc), 0, _none());
        r.refundTo = address(exec);
        vm.prank(user);
        vm.expectRevert(SwapRouter.InvalidRefundTo.selector);
        exec.execute{value: 1 ether}(r);
    }

    function test_receive_acceptsPlainEth() public {
        vm.prank(user);
        (bool ok,) = address(exec).call{value: 1 ether}("");
        assertTrue(ok);
        assertEq(address(exec).balance, 1 ether);
    }

    // ═════════════════════════ 8b. native ETH as tokenIn / tokenOut / checkToken ═════════════════════════

    /// Pushes `amt` of a fresh MockWETH into the executor and returns it.
    function _pushedWeth(uint256 amt) internal returns (MockWETH weth) {
        weth = new MockWETH();
        vm.startPrank(user);
        weth.deposit{value: amt}();
        weth.transfer(address(exec), amt);
        vm.stopPrank();
    }

    function _unwrapRoute(MockWETH weth, uint256 amt, uint256 minOut)
        internal
        view
        returns (SwapRouter.Route memory)
    {
        return _route(
            address(weth),
            amt,
            exec.NATIVE(),
            minOut,
            _one(_call(address(weth), abi.encodeCall(MockWETH.withdraw, (amt))))
        );
    }

    function test_native_out_sentToReceiver() public {
        MockWETH weth = _pushedWeth(1 ether);
        uint256 userBefore = user.balance;
        uint256 out = _exec(_unwrapRoute(weth, 1 ether, 1 ether));
        assertEq(out, 1 ether);
        assertEq(receiver.balance, 1 ether, "receiver got native output");
        assertEq(user.balance, userBefore, "nothing refunded to refundTo");
        assertEq(address(exec).balance, 0);
    }

    function test_native_out_belowMinOut_reverts() public {
        MockWETH weth = _pushedWeth(1 ether);
        SwapRouter.Route memory r = _unwrapRoute(weth, 1 ether, 1 ether + 1);
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(SwapRouter.InsufficientOutput.selector, 1 ether, 1 ether + 1));
        exec.execute(r);
    }

    function test_native_out_standingEthNotCounted() public {
        vm.deal(address(exec), 1 ether);
        uint256 out = _exec(_route(address(vaUSDC), 0, exec.NATIVE(), 0, _none()));
        assertEq(out, 0);
        assertEq(receiver.balance, 0);
        assertEq(address(exec).balance, 1 ether, "standing ETH untouched");
    }

    function test_native_out_receiverRejectsEth_reverts() public {
        MockWETH weth = _pushedWeth(1 ether);
        SwapRouter.Route memory r = _unwrapRoute(weth, 1 ether, 0);
        r.receiver = address(new RejectEth());
        vm.prank(user);
        vm.expectRevert(Address.FailedInnerCall.selector);
        exec.execute(r);
    }

    function test_native_in_wrapToWeth() public {
        MockWETH weth = new MockWETH();
        SwapRouter.Call memory c = _call(address(weth), abi.encodeCall(MockWETH.deposit, ()));
        c.value = 1 ether;
        uint256 userBefore = user.balance;
        uint256 out = _execValue(_route(exec.NATIVE(), 1 ether, address(weth), 1 ether, _one(c)), 1 ether);
        assertEq(out, 1 ether);
        assertEq(weth.balanceOf(receiver), 1 ether, "receiver got WETH");
        assertEq(userBefore - user.balance, 1 ether, "exactly msg.value spent");
        assertEq(address(exec).balance, 0);
    }

    function test_native_in_unspentRefunded() public {
        MockWETH weth = new MockWETH();
        SwapRouter.Call memory c = _call(address(weth), abi.encodeCall(MockWETH.deposit, ()));
        c.value = 0.4 ether;
        uint256 userBefore = user.balance;
        _execValue(_route(exec.NATIVE(), 1 ether, address(weth), 0.4 ether, _one(c)), 1 ether);
        assertEq(userBefore - user.balance, 0.4 ether, "unspent native input refunded");
    }

    function test_native_in_standingEthDoesNotFundInput() public {
        vm.deal(address(exec), 5 ether);
        SwapRouter.Route memory r = _route(exec.NATIVE(), 1 ether, address(usdc), 0, _none());
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(SwapRouter.InsufficientInput.selector, 0.5 ether, 1 ether));
        exec.execute{value: 0.5 ether}(r);
    }

    function test_native_inEqualsOut_onlyNetGainIsOutput() public {
        uint256 userBefore = user.balance;
        uint256 out = _execValue(_route(exec.NATIVE(), 1 ether, exec.NATIVE(), 0, _none()), 1 ether);
        assertEq(out, 0, "msg.value is not output");
        assertEq(receiver.balance, 0);
        assertEq(user.balance, userBefore, "msg.value refunded");
    }

    function test_native_stepCheck() public {
        MockWETH weth = _pushedWeth(1 ether);
        SwapRouter.Route memory r = _unwrapRoute(weth, 1 ether, 0);
        r.calls[0].checkToken = exec.NATIVE();
        r.calls[0].checkMinOut = 1 ether + 1;
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(SwapRouter.StepCheckFailed.selector, 0));
        exec.execute(r);

        r.calls[0].checkMinOut = 1 ether;
        assertEq(_exec(r), 1 ether);
    }

    function test_native_sweepEntrySkipped() public {
        uint256 userBefore = user.balance;
        SwapRouter.Route memory r = _route(address(vaUSDC), 0, address(usdc), 0, _none());
        r.sweep = new address[](1);
        r.sweep[0] = exec.NATIVE();
        _execValue(r, 1 ether);
        assertEq(user.balance, userBefore, "ETH refunded once via the ETH refund");
        assertEq(address(exec).balance, 0);
    }

    // ═════════════════════════ 9. sweep ═════════════════════════

    function _dustyRoute() internal view returns (SwapRouter.Route memory) {
        // redeem -> 105 USDC, dex pulls only 104 -> 1 USDC intermediate dust
        return _route(
            address(vaUSDC),
            AMOUNT_IN,
            address(usdt),
            0,
            _two(_withdraw(AMOUNT_IN), _swap(address(usdc), 104e18, address(usdt), 104e18))
        );
    }

    function test_sweep_empty_dustStrandedThenClaimable() public {
        _push(vaUSDC, AMOUNT_IN);
        _exec(_dustyRoute());
        assertEq(usdc.balanceOf(address(exec)), 1e18, "dust stranded");

        SwapRouter.Route memory r = _route(address(vaUSDC), 0, address(usdt), 0, _none());
        r.refundTo = attacker;
        r.sweep = new address[](1);
        r.sweep[0] = address(usdc);
        vm.prank(attacker);
        exec.execute(r);
        assertEq(usdc.balanceOf(attacker), 1e18);
    }

    function test_sweep_duplicateTokens() public {
        _push(vaUSDC, AMOUNT_IN);
        SwapRouter.Route memory r = _dustyRoute();
        r.sweep = new address[](2);
        r.sweep[0] = address(usdc);
        r.sweep[1] = address(usdc);
        _exec(r);
        assertEq(usdc.balanceOf(user), 1e18);
    }

    function test_sweep_zeroBalanceSkipped() public {
        _push(vaUSDC, AMOUNT_IN);
        SwapRouter.Route memory r = _redeemRoute(AMOUNT_IN, USDC_OUT);
        r.sweep = new address[](1);
        r.sweep[0] = address(usdt); // never held
        _exec(r);
        assertEq(usdt.balanceOf(user), 0);
    }

    /// [finding] `sweep` is documented to exclude tokenOut but isn't enforced: pre-held tokenOut leaks.
    function test_finding_sweepIncludingTokenOut_leaksPreHeld() public {
        usdc.mint(address(exec), 7e18);
        _push(vaUSDC, AMOUNT_IN);
        SwapRouter.Route memory r = _redeemRoute(AMOUNT_IN, USDC_OUT);
        r.sweep = new address[](1);
        r.sweep[0] = address(usdc);
        _exec(r);
        assertEq(usdc.balanceOf(receiver), USDC_OUT);
        assertEq(usdc.balanceOf(user), 7e18, "pre-held tokenOut swept to refundTo");
    }

    function test_sweep_codelessToken_reverts() public {
        SwapRouter.Route memory r = _route(address(vaUSDC), 0, address(usdc), 0, _none());
        r.sweep = new address[](1);
        r.sweep[0] = address(0);
        vm.prank(user);
        vm.expectRevert();
        exec.execute(r);
    }

    // ═════════════════════════ 10. reentrancy & misc ═════════════════════════

    function test_reentrancy_stepCallsExecute_reverts() public {
        SwapRouter.Route memory inner = _route(address(vaUSDC), 0, address(usdc), 0, _none());
        SwapRouter.Route memory r = _route(
            address(vaUSDC),
            0,
            address(usdc),
            0,
            _one(_call(address(exec), abi.encodeCall(SwapRouter.execute, (inner))))
        );
        vm.prank(user);
        vm.expectRevert(ReentrancyGuard.ReentrancyGuardReentrantCall.selector);
        exec.execute(r);
    }

    function test_reentrancy_stepCallsAdmin_reverts() public {
        SwapRouter.Route memory r = _route(
            address(vaUSDC),
            0,
            address(usdc),
            0,
            _one(_call(address(exec), abi.encodeCall(SwapRouter.setAllowedAdapter, (attacker, true))))
        );
        vm.prank(attacker);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, address(exec)));
        exec.execute(r);
    }

    function test_emptyCalls_fundedInput_fullyRefunded() public {
        _push(vaUSDC, AMOUNT_IN);
        uint256 before = vaUSDC.balanceOf(user);
        assertEq(_exec(_route(address(vaUSDC), AMOUNT_IN, address(usdc), 0, _none())), 0);
        assertEq(vaUSDC.balanceOf(user) - before, AMOUNT_IN);
    }
}

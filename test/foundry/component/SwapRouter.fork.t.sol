// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {SwapRouter, IERC20} from "src/components/SwapRouter.sol";

/**
 * Real Base-fork tests: the UI screenshot scenarios, fixed.
 *
 *  1) vaUSDC -> USDC          single real Vesper v1 redeem (0 slippage)
 *  2) vaUSDC -> USDC -> syrupUSDC   Vesper redeem + REAL LiFi swap (the actual zap-in)
 *  3) ETH -> WETH -> vaETH    native wrap + Vesper deposit (zap-in from native ETH)
 *  4) vaETH -> WETH -> ETH    Vesper redeem + native unwrap (zap-out to native ETH)
 *
 * Requires BASE_FORK_NODE_URL. Skips cleanly when unset so `forge test` stays green.
 * The LiFi blob in test (2) is pinned to FORK_BLOCK; re-fetch to re-run at another block.
 */
interface IVPoolV1 {
    function deposit(uint256 amount) external;
    function withdraw(uint256 shares) external;
    function pricePerShare() external view returns (uint256);
    function token() external view returns (address);
}

interface IWETH {
    function deposit() external payable;
    function withdraw(uint256 amount) external;
}

contract SwapRouterForkTest is Test {
    // Base mainnet
    address constant VAUSDC = 0x1e41238aCd3A9fF90b0DCB9ea96Cf45F104e09Ef; // Vesper v1 pool (18 dec)
    address constant USDC = 0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913; // 6 dec
    address constant SYRUP = 0x660975730059246A68521a3e2FBD4740173100f5; // Maple syrupUSDC (6 dec)
    address constant LIFI = 0x1231DEB6f5749EF6cE6943a275A1D3E7486F4EaE; // LiFi Diamond
    address constant WETH = 0x4200000000000000000000000000000000000006;
    address constant VAETH = 0x82562507429876486B60AF4F32390ef0947b3d13; // Vesper v5 pool (WETH)

    // pinned for the LiFi blob (test 2)
    uint256 constant FORK_BLOCK = 47198854;
    uint256 constant AMOUNT_IN = 100e18; // vaUSDC
    uint256 constant EXPECTED_USDC = 111822900; // 100 * pricePerShare(1.118229)
    uint256 constant SYRUP_MIN = 95049522; // LiFi toAmountMin

    // executor is etched here so the captured LiFi blob's fromAddress matches.
    address constant EXEC_AT = 0x000000000000000000000000000000000000dEaD;
    bytes constant LIFI_DATA =
        hex"5fd9ae2e19f5b9f55f278af4ca8f4651761aa332840de64e7a1d0dede1429e5e4551f36c00000000000000000000000000000000000000000000000000000000000000c00000000000000000000000000000000000000000000000000000000000000100000000000000000000000000000000000000000000000000000000000000dead0000000000000000000000000000000000000000000000000000000005aa5732000000000000000000000000000000000000000000000000000000000000016000000000000000000000000000000000000000000000000000000000000000086c6966692d617069000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000002a30783030303030303030303030303030303030303030303030303030303030303030303030303030303000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000200000000000000000000000000000000000000000000000000000000000000400000000000000000000000000000000000000000000000000000000000000200000000000000000000000000c18d9e84b8687a2645447a61e52c455dac1675e1000000000000000000000000c18d9e84b8687a2645447a61e52c455dac1675e1000000000000000000000000833589fcd6edb6e08f4c7c32d4f71b54bda02913000000000000000000000000833589fcd6edb6e08f4c7c32d4f71b54bda029130000000000000000000000000000000000000000000000000000000006aa483400000000000000000000000000000000000000000000000000000000000000e0000000000000000000000000000000000000000000000000000000000000000100000000000000000000000000000000000000000000000000000000000000a4332d746b000000000000000000000000833589fcd6edb6e08f4c7c32d4f71b54bda0291300000000000000000000000000000000000000000000000000000000000000400000000000000000000000000000000000000000000000000000000000000001000000000000000000000000c06ebbefd94032b85424d51906e2a335efae264b000000000000000000000000000000000000000000000000000000000004440500000000000000000000000000000000000000000000000000000000000000000000000000000000c87de04e2ec1f4282dff2933a2d58199f688fc3d000000000000000000000000c87de04e2ec1f4282dff2933a2d58199f688fc3d000000000000000000000000833589fcd6edb6e08f4c7c32d4f71b54bda02913000000000000000000000000660975730059246a68521a3e2fbd4740173100f50000000000000000000000000000000000000000000000000000000006a6042f00000000000000000000000000000000000000000000000000000000000000e0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000c33f0bde25a491ec9aa0a6c2372131a0502aba6188269ab52cacb500000000000000000000000006a6042f00000000000000000000000005aa573206ec9aa0a6c2372131a0502aba6188269ab52cacb51231deb6f5749ef6ce6943a275a1d3e7486f4eae833589fcd6edb6e08f4c7c32d4f71b54bda02913660975730059246a68521a3e2fbd4740173100f59a972d8c3a8dd27e5811cbcb75ebdac924fb53a15d0ee6273f9ad78e80418c2dd203269b2aafcf8b45050204f90bb634eac1f7178c0301ff0000000000000000000000000000000000000000000000000000000000";

    address user = makeAddr("user");
    address receiver = makeAddr("receiver");
    bool skipAll;

    function setUp() public {
        string memory url = vm.envOr("BASE_FORK_NODE_URL", string(""));
        if (bytes(url).length == 0) {
            skipAll = true;
            return;
        }
        vm.createSelectFork(url, FORK_BLOCK);
    }

    // ── 1) vaUSDC -> USDC : real Vesper redeem, 0 slippage ──
    function test_fork_vaUSDC_to_USDC_vesperRedeem() public {
        if (skipAll) {
            vm.skip(true);
            return;
        }
        SwapRouter exec = new SwapRouter(address(this));
        assertEq(IVPoolV1(VAUSDC).token(), USDC, "underlying != USDC");

        uint256 pps = IVPoolV1(VAUSDC).pricePerShare();
        uint256 expectedUsdc = (AMOUNT_IN * pps) / 1e18;
        uint256 minOut = (expectedUsdc * 995) / 1000;

        SwapRouter.Call[] memory calls = new SwapRouter.Call[](1);
        calls[0] = SwapRouter.Call({
            target: VAUSDC,
            data: abi.encodeWithSignature("withdraw(uint256)", AMOUNT_IN),
            value: 0,
            isDelegateCall: false,
            checkToken: USDC,
            checkMinOut: minOut,
            approveToken: address(0),
            approveSpender: address(0),
            approveAmount: 0
        });

        SwapRouter.Route memory route = SwapRouter.Route({
            tokenIn: IERC20(VAUSDC),
            amountIn: AMOUNT_IN,
            tokenOut: IERC20(USDC),
            minOut: minOut,
            receiver: receiver,
            refundTo: user,
            calls: calls,
            sweep: new address[](0)
        });

        deal(VAUSDC, user, AMOUNT_IN);
        vm.startPrank(user);
        IERC20(VAUSDC).transfer(address(exec), AMOUNT_IN); // push-in (no approval)
        uint256 out = exec.execute(route);
        vm.stopPrank();

        assertApproxEqRel(out, expectedUsdc, 0.01e18, "not ~ pricePerShare");
        assertEq(IERC20(USDC).balanceOf(receiver), out, "receiver USDC");
        emit log_named_decimal_uint("[1] vaUSDC in   ", AMOUNT_IN, 18);
        emit log_named_decimal_uint("[1] USDC out    ", out, 6);
    }

    // ── 2) vaUSDC -> USDC (Vesper) -> syrupUSDC (LiFi) : the real zap-in ──
    function test_fork_vaUSDC_to_syrupUSDC_vesper_then_lifi() public {
        if (skipAll) {
            vm.skip(true);
            return;
        }
        // etch the executor at the address the LiFi blob was quoted for
        vm.etch(EXEC_AT, type(SwapRouter).runtimeCode);
        SwapRouter exec = SwapRouter(payable(EXEC_AT));

        require(IVPoolV1(VAUSDC).pricePerShare() == 1118229, "pps drifted; re-fetch LiFi blob");

        // EXEC_AT is the address the LiFi blob was quoted for (its `fromAddress`). It is a
        // real Base address that pre-holds tokens, so we assert on balance DELTAS — which is
        // exactly the invariant the executor guarantees (no NET intermediate retained).
        uint256 usdcBefore = IERC20(USDC).balanceOf(EXEC_AT);
        uint256 syrupBefore = IERC20(SYRUP).balanceOf(receiver);

        SwapRouter.Call[] memory calls = new SwapRouter.Call[](2);
        // hop 0: Vesper redeem vaUSDC -> USDC (exact, no approval, CALL)
        calls[0] = SwapRouter.Call({
            target: VAUSDC,
            data: abi.encodeWithSignature("withdraw(uint256)", AMOUNT_IN),
            value: 0,
            isDelegateCall: false,
            checkToken: USDC,
            checkMinOut: EXPECTED_USDC,
            approveToken: address(0),
            approveSpender: address(0),
            approveAmount: 0
        });
        // hop 1: LiFi USDC -> syrupUSDC (real aggregator calldata, CALL)
        calls[1] = SwapRouter.Call({
            target: LIFI,
            data: LIFI_DATA,
            value: 0,
            isDelegateCall: false,
            checkToken: SYRUP,
            checkMinOut: SYRUP_MIN,
            approveToken: USDC,
            approveSpender: LIFI,
            approveAmount: EXPECTED_USDC
        });

        SwapRouter.Route memory route = SwapRouter.Route({
            tokenIn: IERC20(VAUSDC),
            amountIn: AMOUNT_IN,
            tokenOut: IERC20(SYRUP),
            minOut: SYRUP_MIN,
            receiver: receiver,
            refundTo: user,
            calls: calls,
            sweep: new address[](0)
        });

        deal(VAUSDC, user, AMOUNT_IN);
        vm.startPrank(user);
        IERC20(VAUSDC).transfer(address(exec), AMOUNT_IN); // push-in (no approval)
        uint256 out = exec.execute(route);
        vm.stopPrank();

        assertGe(out, SYRUP_MIN, "below LiFi minOut");
        assertEq(IERC20(SYRUP).balanceOf(receiver) - syrupBefore, out, "receiver got syrupUSDC");
        assertEq(IERC20(USDC).balanceOf(EXEC_AT), usdcBefore, "no NET intermediate USDC retained");
        emit log_named_decimal_uint("[2] vaUSDC in     ", AMOUNT_IN, 18);
        emit log_named_decimal_uint("[2] syrupUSDC out ", out, 6);
    }

    // ── 3) ETH -> WETH -> vaETH : native wrap + Vesper deposit ──
    // tokenIn = NATIVE: the input is msg.value (no push-in transfer).
    function test_fork_ETH_to_vaETH_wrap_then_vesperDeposit() public {
        if (skipAll) {
            vm.skip(true);
            return;
        }
        SwapRouter exec = new SwapRouter(address(this));
        assertEq(IVPoolV1(VAETH).token(), WETH, "underlying != WETH");

        uint256 amount = 0.05 ether;
        uint256 expectedShares = (amount * 1e18) / IVPoolV1(VAETH).pricePerShare();
        uint256 minShares = (expectedShares * 999) / 1000;

        SwapRouter.Call[] memory calls = new SwapRouter.Call[](2);
        // hop 0: ETH -> WETH (1:1, exact, funded by msg.value)
        calls[0] = SwapRouter.Call({
            target: WETH,
            data: abi.encodeCall(IWETH.deposit, ()),
            value: amount,
            isDelegateCall: false,
            checkToken: WETH,
            checkMinOut: amount,
            approveToken: address(0),
            approveSpender: address(0),
            approveAmount: 0
        });
        // hop 1: WETH -> vaETH (Vesper deposit mints shares to msg.sender = executor)
        calls[1] = SwapRouter.Call({
            target: VAETH,
            data: abi.encodeCall(IVPoolV1.deposit, (amount)),
            value: 0,
            isDelegateCall: false,
            checkToken: VAETH,
            checkMinOut: minShares,
            approveToken: WETH,
            approveSpender: VAETH,
            approveAmount: amount
        });

        SwapRouter.Route memory route = SwapRouter.Route({
            tokenIn: IERC20(exec.NATIVE()),
            amountIn: amount,
            tokenOut: IERC20(VAETH),
            minOut: minShares,
            receiver: receiver,
            refundTo: user,
            calls: calls,
            sweep: new address[](0)
        });

        vm.deal(user, amount);
        vm.prank(user);
        uint256 out = exec.execute{value: amount}(route);

        assertEq(user.balance, 0, "user spent exactly msg.value");
        assertEq(IERC20(VAETH).balanceOf(receiver), out, "receiver vaETH");
        assertApproxEqRel(out, expectedShares, 0.001e18, "not ~ amount / pricePerShare");
        assertEq(IERC20(WETH).balanceOf(address(exec)), 0, "no WETH retained");
        assertEq(IERC20(VAETH).balanceOf(address(exec)), 0, "no vaETH retained");
        assertEq(address(exec).balance, 0, "no ETH retained");
        emit log_named_decimal_uint("[3] ETH in       ", amount, 18);
        emit log_named_decimal_uint("[3] vaETH out    ", out, 18);
    }

    // ── 4) vaETH -> WETH -> ETH : Vesper redeem + native unwrap ──
    // tokenOut = NATIVE: the unwrapped ETH is the output, guarded by minOut and sent to receiver.
    // The unwrap amount is fixed at quote time, so WETH rounding dust is swept back to refundTo.
    function test_fork_vaETH_to_ETH_vesperRedeem_then_unwrap() public {
        if (skipAll) {
            vm.skip(true);
            return;
        }
        SwapRouter exec = new SwapRouter(address(this));

        // small enough to be served from the pool's idle WETH (no strategy pull)
        uint256 shares = 0.05e18;
        uint256 expectedWeth = (shares * IVPoolV1(VAETH).pricePerShare()) / 1e18;
        uint256 minWeth = (expectedWeth * 999) / 1000;

        SwapRouter.Call[] memory calls = new SwapRouter.Call[](2);
        // hop 0: Vesper redeem vaETH -> WETH
        calls[0] = SwapRouter.Call({
            target: VAETH,
            data: abi.encodeCall(IVPoolV1.withdraw, (shares)),
            value: 0,
            isDelegateCall: false,
            checkToken: WETH,
            checkMinOut: minWeth,
            approveToken: address(0),
            approveSpender: address(0),
            approveAmount: 0
        });
        // hop 1: WETH -> ETH (unwrap the guaranteed amount; any excess WETH is swept)
        calls[1] = SwapRouter.Call({
            target: WETH,
            data: abi.encodeCall(IWETH.withdraw, (minWeth)),
            value: 0,
            isDelegateCall: false,
            checkToken: address(0),
            checkMinOut: 0,
            approveToken: address(0),
            approveSpender: address(0),
            approveAmount: 0
        });

        SwapRouter.Route memory route = SwapRouter.Route({
            tokenIn: IERC20(VAETH),
            amountIn: shares,
            tokenOut: IERC20(exec.NATIVE()),
            minOut: minWeth,
            receiver: receiver,
            refundTo: user,
            calls: calls,
            sweep: new address[](1)
        });
        route.sweep[0] = WETH;

        deal(VAETH, user, shares);
        uint256 ethBefore = receiver.balance;
        uint256 wethBefore = IERC20(WETH).balanceOf(user);

        vm.startPrank(user);
        IERC20(VAETH).transfer(address(exec), shares); // push-in (no approval)
        uint256 out = exec.execute(route);
        vm.stopPrank();

        uint256 dust = IERC20(WETH).balanceOf(user) - wethBefore;
        assertEq(out, minWeth, "output is the unwrapped ETH");
        assertEq(receiver.balance - ethBefore, out, "receiver got native ETH");
        assertApproxEqRel(out + dust, expectedWeth, 0.001e18, "not ~ shares * pricePerShare");
        assertEq(IERC20(VAETH).balanceOf(user), 0, "all shares spent");
        assertEq(IERC20(WETH).balanceOf(address(exec)), 0, "no WETH retained");
        assertEq(IERC20(VAETH).balanceOf(address(exec)), 0, "no vaETH retained");
        assertEq(address(exec).balance, 0, "no ETH retained");
        emit log_named_decimal_uint("[4] vaETH in     ", shares, 18);
        emit log_named_decimal_uint("[4] ETH out      ", out, 18);
        emit log_named_decimal_uint("[4] WETH dust    ", dust, 18);
    }
}

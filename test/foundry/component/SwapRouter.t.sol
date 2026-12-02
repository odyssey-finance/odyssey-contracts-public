// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {SwapRouter, IERC20} from "src/components/SwapRouter.sol";

// ── minimal mocks (no external deps) ─────────────────────────────────────────
contract MockERC20 {
    string public name;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    constructor(string memory n) {
        name = n;
    }

    function mint(address to, uint256 amt) external {
        balanceOf[to] += amt;
    }

    function burn(address from, uint256 amt) external {
        balanceOf[from] -= amt;
    }

    function approve(address s, uint256 a) external returns (bool) {
        allowance[msg.sender][s] = a;
        return true;
    }

    function transfer(address to, uint256 a) external returns (bool) {
        balanceOf[msg.sender] -= a;
        balanceOf[to] += a;
        return true;
    }

    function transferFrom(address f, address to, uint256 a) external returns (bool) {
        if (f != msg.sender) {
            uint256 al = allowance[f][msg.sender];
            if (al != type(uint256).max) allowance[f][msg.sender] = al - a;
        }
        balanceOf[f] -= a;
        balanceOf[to] += a;
        return true;
    }
}

/// Vesper-v1-style pool: withdraw(shares) burns msg.sender's vault tokens and
/// sends `shares * pps / 1e18` underlying to msg.sender. No approval needed (own shares).
contract MockVault {
    MockERC20 public immutable vToken;
    MockERC20 public immutable underlying;
    uint256 public pps; // price per share, 1e18

    constructor(MockERC20 vToken_, MockERC20 underlying_, uint256 pps_) {
        vToken = vToken_;
        underlying = underlying_;
        pps = pps_;
    }

    function withdraw(uint256 shares) external {
        vToken.burn(msg.sender, shares);
        underlying.transfer(msg.sender, (shares * pps) / 1e18);
    }
}

/// Trivial DEX: pulls `amountIn` tokenIn from caller, sends `amountOut` tokenOut to `to`.
contract MockDex {
    function swap(MockERC20 tokenIn, uint256 amountIn, MockERC20 tokenOut, uint256 amountOut, address to) external {
        tokenIn.transferFrom(msg.sender, address(this), amountIn);
        tokenOut.transfer(to, amountOut);
    }
}

contract SwapRouterTest is Test {
    SwapRouter exec;
    MockERC20 vaUSDC; // wrapper (tokenIn)
    MockERC20 usdc;
    MockERC20 usdt;
    MockVault vault;
    MockDex dex;

    address user = address(0xA11CE);
    address receiver = address(0xBEEF);

    function setUp() public {
        exec = new SwapRouter(address(this));
        vaUSDC = new MockERC20("vaUSDC");
        usdc = new MockERC20("USDC");
        usdt = new MockERC20("USDT");
        vault = new MockVault(vaUSDC, usdc, 1.05e18); // 1 vaUSDC -> 1.05 USDC (non-1:1, exact)
        dex = new MockDex();

        // fund the vault with USDC liquidity and the dex with USDT
        usdc.mint(address(vault), 1_000_000e18);
        usdt.mint(address(dex), 1_000_000e18);

        // user holds vaUSDC; each test PUSHES the input into the executor (transfer-in, no approval)
        vaUSDC.mint(user, 1_000e18);
    }

    function _vesperWithdrawCall(
        uint256 shares,
        uint256 minUsdc
    ) internal view returns (SwapRouter.Call memory) {
        return
            SwapRouter.Call({
                target: address(vault),
                data: abi.encodeWithSignature("withdraw(uint256)", shares),
                value: 0,
                isDelegateCall: false,
                checkToken: address(usdc),
                checkMinOut: minUsdc,
                approveToken: address(0),
                approveSpender: address(0),
                approveAmount: 0
            });
    }

    // ── 1. single-hop: vaUSDC -> USDC via Vesper redeem (exact, 0 slippage) ──
    function test_singleHop_vesperRedeem() public {
        uint256 amountIn = 100e18;
        uint256 expectUsdc = (amountIn * 1.05e18) / 1e18; // 105 USDC

        SwapRouter.Call[] memory calls = new SwapRouter.Call[](1);
        calls[0] = _vesperWithdrawCall(amountIn, expectUsdc);

        SwapRouter.Route memory route = SwapRouter.Route({
            tokenIn: IERC20(address(vaUSDC)),
            amountIn: amountIn,
            tokenOut: IERC20(address(usdc)),
            minOut: expectUsdc,
            receiver: receiver,
            refundTo: user,
            calls: calls,
            sweep: new address[](0)
        });

        vm.startPrank(user);
        vaUSDC.transfer(address(exec), amountIn); // push-in (no approval)
        uint256 out = exec.execute(route);
        vm.stopPrank();

        assertEq(out, expectUsdc, "amountOut");
        assertEq(usdc.balanceOf(receiver), expectUsdc, "receiver USDC");
        assertEq(usdc.balanceOf(address(exec)), 0, "no USDC stuck");
        assertEq(vaUSDC.balanceOf(address(exec)), 0, "no vaUSDC stuck");
    }

    // ── 2. two-hop: vaUSDC -> USDC (redeem) -> USDT (dex). Threading + boundary. ──
    function test_twoHop_redeemThenDex() public {
        uint256 amountIn = 100e18;
        uint256 usdcMid = (amountIn * 1.05e18) / 1e18; // 105 USDC
        uint256 usdtOut = 104e18; // dex gives 104 USDT for 105 USDC (1bps-ish)

        SwapRouter.Call[] memory calls = new SwapRouter.Call[](2);
        calls[0] = _vesperWithdrawCall(amountIn, usdcMid);
        calls[1] = SwapRouter.Call({
            target: address(dex),
            data: abi.encodeWithSignature(
                "swap(address,uint256,address,uint256,address)",
                address(usdc),
                usdcMid,
                address(usdt),
                usdtOut,
                address(exec)
            ),
            value: 0,
            isDelegateCall: false,
            checkToken: address(usdt),
            checkMinOut: usdtOut,
            approveToken: address(usdc),
            approveSpender: address(dex),
            approveAmount: usdcMid
        });

        SwapRouter.Route memory route = SwapRouter.Route({
            tokenIn: IERC20(address(vaUSDC)),
            amountIn: amountIn,
            tokenOut: IERC20(address(usdt)),
            minOut: usdtOut,
            receiver: receiver,
            refundTo: user,
            calls: calls,
            sweep: new address[](0)
        });

        vm.startPrank(user);
        vaUSDC.transfer(address(exec), amountIn); // push-in (no approval)
        uint256 out = exec.execute(route);
        vm.stopPrank();

        assertEq(out, usdtOut, "amountOut USDT");
        assertEq(usdt.balanceOf(receiver), usdtOut, "receiver USDT");
        assertEq(usdc.balanceOf(address(exec)), 0, "no intermediate USDC stuck");
    }

    // ── 2b. sweep: intermediate dust (carry buffer / rounding) returns to refundTo ──
    function test_sweep_returnsIntermediateDust() public {
        uint256 amountIn = 100e18;
        uint256 producedUsdc = (amountIn * 1.05e18) / 1e18; // vault redeem -> 105 USDC
        uint256 usdcConsumed = 104e18; // DEX pulls only 104 (1 USDC carry-buffer dust left behind)
        uint256 usdtOut = 104e18;

        SwapRouter.Call[] memory calls = new SwapRouter.Call[](2);
        calls[0] = _vesperWithdrawCall(amountIn, producedUsdc);
        calls[1] = SwapRouter.Call({
            target: address(dex),
            data: abi.encodeWithSignature(
                "swap(address,uint256,address,uint256,address)",
                address(usdc),
                usdcConsumed,
                address(usdt),
                usdtOut,
                address(exec)
            ),
            value: 0,
            isDelegateCall: false,
            checkToken: address(usdt),
            checkMinOut: usdtOut,
            approveToken: address(usdc),
            approveSpender: address(dex),
            approveAmount: usdcConsumed
        });

        address[] memory sweep = new address[](1);
        sweep[0] = address(usdc); // the intermediate token

        SwapRouter.Route memory route = SwapRouter.Route({
            tokenIn: IERC20(address(vaUSDC)),
            amountIn: amountIn,
            tokenOut: IERC20(address(usdt)),
            minOut: usdtOut,
            receiver: receiver,
            refundTo: user,
            calls: calls,
            sweep: sweep
        });

        vm.startPrank(user);
        vaUSDC.transfer(address(exec), amountIn); // push-in (no approval)
        exec.execute(route);
        vm.stopPrank();

        assertEq(usdt.balanceOf(receiver), usdtOut, "receiver got USDT");
        // the 1 USDC of intermediate dust is returned to refundTo, not stranded in the executor
        assertEq(usdc.balanceOf(user), producedUsdc - usdcConsumed, "intermediate dust swept to refundTo");
        assertEq(usdc.balanceOf(address(exec)), 0, "no intermediate USDC stuck in executor");
    }

    // ── 3. boundary guard: output below minOut reverts (value safety) ──
    function test_revert_whenBelowMinOut() public {
        uint256 amountIn = 100e18;
        uint256 actualUsdc = (amountIn * 1.05e18) / 1e18; // 105
        uint256 minOut = 200e18; // demand more than achievable

        SwapRouter.Call[] memory calls = new SwapRouter.Call[](1);
        calls[0] = _vesperWithdrawCall(amountIn, 0); // no per-step check; rely on final boundary

        SwapRouter.Route memory route = SwapRouter.Route({
            tokenIn: IERC20(address(vaUSDC)),
            amountIn: amountIn,
            tokenOut: IERC20(address(usdc)),
            minOut: minOut,
            receiver: receiver,
            refundTo: user,
            calls: calls,
            sweep: new address[](0)
        });

        vm.startPrank(user);
        vaUSDC.transfer(address(exec), amountIn); // push-in (no approval)
        vm.expectRevert(abi.encodeWithSelector(SwapRouter.InsufficientOutput.selector, actualUsdc, minOut));
        exec.execute(route);
        vm.stopPrank();
    }

    // ── 4. funding guard: execute reverts if the caller under-funds the route (transfer-in model) ──
    function test_revert_whenNotFunded() public {
        uint256 amountIn = 100e18;

        SwapRouter.Call[] memory calls = new SwapRouter.Call[](1);
        calls[0] = _vesperWithdrawCall(amountIn, 0);

        SwapRouter.Route memory route = SwapRouter.Route({
            tokenIn: IERC20(address(vaUSDC)),
            amountIn: amountIn,
            tokenOut: IERC20(address(usdc)),
            minOut: 0,
            receiver: receiver,
            refundTo: user,
            calls: calls,
            sweep: new address[](0)
        });

        // Push in LESS than amountIn → execute must revert before running any call.
        uint256 underfunded = amountIn - 1;
        vm.startPrank(user);
        vaUSDC.transfer(address(exec), underfunded);
        vm.expectRevert(abi.encodeWithSelector(SwapRouter.InsufficientInput.selector, underfunded, amountIn));
        exec.execute(route);
        vm.stopPrank();
    }
}

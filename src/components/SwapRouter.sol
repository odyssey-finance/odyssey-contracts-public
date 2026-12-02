// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/**
 * SwapRouter — runs a caller-supplied conversion route (tokenIn -> tokenOut)
 * and guarantees value safety via a single boundary check, so ARBITRARY (partner)
 * adapter calldata can run permissionlessly.
 *
 * Why it's safe without a per-route allowlist:
 *  1. PUSH-IN input, NO approvals: the caller TRANSFERS `amountIn` of `tokenIn` into this
 *     contract in the same tx; `execute` spends that balance. It NEVER does transferFrom and
 *     needs NO ERC-20 approval. This is deliberate — steps run as arbitrary CALLs with this
 *     contract as msg.sender, so a standing allowance TO this contract would be drainable by
 *     anyone (craft a route whose call is `victimToken.transferFrom(victim, attacker, allowance)`).
 *     With no approvals to spend, that whole class is impossible.
 *  2. minOut boundary: the caller gets >= minOut of tokenOut or the tx reverts and keeps
 *     tokenIn. A hostile call can force a revert or capture value above minOut, but the caller's
 *     loss is bounded: they always receive at least minOut.
 *  3. CALL (not DELEGATECALL) for arbitrary targets: external calls run in THEIR own
 *     context and cannot corrupt this contract's state/approvals.
 *
 * Two step modes (Call.isDelegateCall):
 *  - DELEGATECALL: only to an allowlisted, audited, *stateless* adapter (balanceOf-threaded,
 *    exact, position-independent). The allowlist is per-ADAPTER CONTRACT (O(protocols)),
 *    NOT per pair.
 *  - CALL: to any target (DEX aggregator / a protocol's own permissionless function),
 *    fully permissionless; guarded purely by the boundary check.
 *
 * Native ETH: `NATIVE` (0xEeee...EEeE) stands for native ETH wherever a token is expected
 * (`Route.tokenIn`, `Route.tokenOut`, `Call.checkToken`). Native input is supplied via
 * `msg.value`; native output is measured as the ETH balance delta and sent to `receiver`, so
 * `minOut` guards it like any ERC-20 output.
 *
 */
contract SwapRouter is ReentrancyGuard, Ownable2Step {
    using SafeERC20 for IERC20;
    using Address for address;

    struct Call {
        address target; // adapter (delegatecall) or protocol/aggregator (call)
        bytes data;
        uint256 value;
        bool isDelegateCall;
        address checkToken; // 0 => no per-step check
        uint256 checkMinOut;
        address approveToken; // 0 => no approval
        address approveSpender;
        uint256 approveAmount;
    }

    struct Route {
        IERC20 tokenIn;
        uint256 amountIn;
        IERC20 tokenOut;
        uint256 minOut; // THE value guard
        address receiver;
        address refundTo;
        Call[] calls;
        address[] sweep; // distinct INTERMEDIATE tokens; leftover dust returned to refundTo
    }

    /// @notice Sentinel for native ETH in `tokenIn` / `tokenOut` / `checkToken`.
    address public constant NATIVE = 0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE;

    /// @notice per-adapter-CONTRACT allowlist for the delegatecall path (O(protocols)).
    mapping(address => bool) private _isAllowedAdapter;

    error AdapterNotAllowed(address target);
    error StepCheckFailed(uint256 index);
    error InsufficientInput(uint256 got, uint256 amountIn);
    error InsufficientOutput(uint256 got, uint256 minOut);
    error InvalidReceiver();
    error InvalidRefundTo();

    event RouteExecuted(address indexed tokenIn, address indexed tokenOut, uint256 amountIn, uint256 amountOut);
    event AdapterAllowed(address indexed adapter, bool allowed);

    /// @param owner_ The contract owner (manages the delegatecall adapter allowlist).
    constructor(address owner_) Ownable(owner_) {}

    /// @notice Whether `adapter_` is allowlisted for the delegatecall path.
    function isAllowedAdapter(address adapter_) external view returns (bool) {
        return _isAllowedAdapter[adapter_];
    }

    function setAllowedAdapter(address adapter_, bool allowed_) external onlyOwner {
        _isAllowedAdapter[adapter_] = allowed_;
        emit AdapterAllowed(adapter_, allowed_);
    }

    /// @notice Execute a bounded conversion route. The caller MUST transfer `route_.amountIn` of
    /// `route_.tokenIn` to THIS contract in the SAME transaction (e.g. a smart-account batch:
    /// [transfer(tokenIn, executor, amountIn), execute(route)]). NO ERC-20 approval to this
    /// contract is needed — and none should ever be granted: steps run as arbitrary CALLs with this
    /// contract as msg.sender, so a standing allowance to it would be drainable by anyone.
    /// Any native ETH a step spends via `Call.value` is funded from `msg.value` (and/or ETH produced
    /// mid-route, e.g. a WETH unwrap); unspent ETH is refunded to `route_.refundTo`.
    /// With `tokenIn == NATIVE`, `amountIn` must be covered by `msg.value` (no push-in transfer).
    /// With `tokenOut == NATIVE`, the output is the route's net ETH gain (on top of `msg.value`).
    function execute(Route calldata route_) external payable nonReentrant returns (uint256 _amountOut) {
        if (route_.receiver == address(0) || route_.receiver == address(this)) revert InvalidReceiver();
        if (route_.refundTo == address(0) || route_.refundTo == address(this)) revert InvalidRefundTo();

        // Snapshot the contract's STANDING ETH (everything except this call's
        // msg.value). Leftover is measured against this so the refund returns only
        // the caller's own unspent/produced ETH and never the standing balance.
        uint256 _ethStart = address(this).balance - msg.value;

        // 1. Input is PUSHED in by the caller in the same tx (no transferFrom, no approval).
        //    Require the route was funded; unspent input is refunded to refundTo at the end.
        //    Native input must come from THIS call's msg.value, never the standing ETH balance.
        bool _nativeIn = address(route_.tokenIn) == NATIVE;
        uint256 _inBalance = _nativeIn ? msg.value : route_.tokenIn.balanceOf(address(this));
        if (_inBalance < route_.amountIn) revert InsufficientInput(_inBalance, route_.amountIn);

        uint256 _outBefore = _balance(address(route_.tokenOut));

        // 2. Run the steps.
        uint256 _len = route_.calls.length;
        for (uint256 i; i < _len; ++i) {
            Call calldata _call = route_.calls[i];

            if (_call.approveToken != address(0)) {
                // Allowance is reset to 0 after every step, so each approve starts from 0 —
                // safe for tokens (USDT) that forbid non-zero→non-zero approval changes.
                IERC20(_call.approveToken).forceApprove(_call.approveSpender, _call.approveAmount);
            }

            uint256 _checkBefore = _call.checkToken == address(0) ? 0 : _balance(_call.checkToken);

            if (_call.isDelegateCall) {
                if (!_isAllowedAdapter[_call.target]) revert AdapterNotAllowed(_call.target);
                _call.target.functionDelegateCall(_call.data);
            } else {
                _call.target.functionCallWithValue(_call.data, _call.value);
            }

            if (_call.approveToken != address(0)) {
                IERC20(_call.approveToken).forceApprove(_call.approveSpender, 0);
            }

            if (_call.checkToken != address(0)) {
                uint256 _checkAfter = _balance(_call.checkToken);
                if (_checkAfter < _checkBefore || _checkAfter - _checkBefore < _call.checkMinOut) {
                    revert StepCheckFailed(i);
                }
            }
        }

        // 3. Boundary check — the single value guarantee.
        _amountOut = _balance(address(route_.tokenOut)) - _outBefore;
        if (_amountOut < route_.minOut) revert InsufficientOutput(_amountOut, route_.minOut);

        // 4. Forward output (BEFORE the ETH refund in step 6, so native output is not refunded);
        //    refund leftover input (dust from over-quote). Unspent native input is refunded in step 6.
        _send(address(route_.tokenOut), route_.receiver, _amountOut);
        if (!_nativeIn) {
            uint256 _dust = route_.tokenIn.balanceOf(address(this));
            if (_dust > 0) route_.tokenIn.safeTransfer(route_.refundTo, _dust);
        }

        // 5. Sweep intermediate-token dust (carry-buffer / rounding / positive slippage) to refundTo.
        //    Callers must exclude tokenIn/tokenOut from `sweep` (not enforced: CALL steps can move
        //    any held balance anyway), otherwise pre-held tokenOut balance is swept to refundTo.
        //    NATIVE entries are skipped: leftover ETH is refunded in step 6.
        uint256 _sweepLen = route_.sweep.length;
        for (uint256 i; i < _sweepLen; ++i) {
            if (route_.sweep[i] == NATIVE) continue;
            uint256 _bal = IERC20(route_.sweep[i]).balanceOf(address(this));
            if (_bal > 0) IERC20(route_.sweep[i]).safeTransfer(route_.refundTo, _bal);
        }

        // 6. Refund leftover native ETH: the caller's unspent `msg.value` plus any
        //    ETH produced mid-route. Measured against `_ethStart`, so the contract's
        //    standing ETH balance is never touched.
        uint256 _ethLeft = address(this).balance - _ethStart;
        if (_ethLeft > 0) Address.sendValue(payable(route_.refundTo), _ethLeft);

        emit RouteExecuted(address(route_.tokenIn), address(route_.tokenOut), route_.amountIn, _amountOut);
    }

    receive() external payable {}

    function _balance(address token_) private view returns (uint256) {
        return token_ == NATIVE ? address(this).balance : IERC20(token_).balanceOf(address(this));
    }

    function _send(address token_, address to_, uint256 amount_) private {
        if (token_ == NATIVE) Address.sendValue(payable(to_), amount_);
        else IERC20(token_).safeTransfer(to_, amount_);
    }
}

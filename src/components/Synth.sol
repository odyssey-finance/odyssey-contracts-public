// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {IPool, IDepositToken, IDebtToken} from "../interfaces/external/ISynth.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {Helpers} from "src/libraries/Helpers.sol";

/// @title Component delegate calls wrapper
library SynthDelegateCalls {
    using Address for address;

    function delegateDeposit(Synth synth_, IDepositToken depositToken_, uint256 amount_) internal {
        address(synth_).functionDelegateCall(abi.encodeCall(Synth.deposit, (depositToken_, amount_)));
    }

    function delegateWithdraw(
        Synth synth_,
        IDepositToken depositToken_,
        uint256 amount_
    ) internal returns (uint256 _withdrawn) {
        bytes memory _ret = address(synth_).functionDelegateCall(
            abi.encodeCall(Synth.withdraw, (depositToken_, amount_))
        );
        return abi.decode(_ret, (uint256));
    }

    function delegateRepay(Synth synth_, IDebtToken debtToken_, uint256 amount_) internal {
        address(synth_).functionDelegateCall(abi.encodeCall(Synth.repay, (debtToken_, amount_)));
    }

    function delegateIssue(Synth synth_, IDebtToken debtToken_, uint256 amount_) internal {
        address(synth_).functionDelegateCall(abi.encodeCall(Synth.issue, (debtToken_, amount_)));
    }
}

/// @title Metronome Synth component
/// @dev This component is implemented to interact with just one pool
/// @dev This contract is meant to be called only by the strategies as a way to extend their capabilities
contract Synth {
    using SafeERC20 for IERC20;

    IPool public immutable pool;

    error AddressIsNull();

    constructor(IPool pool_) {
        if (address(pool_) == address(0)) revert AddressIsNull();

        pool = pool_;
    }

    /// @notice Deposit collateral
    /// @param depositToken_ The deposit token
    /// @param amount_ The amount to deposit (Use `MAX_UINT256` to deposit all balance)
    function deposit(IDepositToken depositToken_, uint256 amount_) external {
        IERC20 _tokenIn = depositToken_.underlying();
        amount_ = Helpers.amountOrAllBalanceIfMax(_tokenIn, amount_);
        if (amount_ == 0) return;

        _tokenIn.forceApprove(address(depositToken_), 0);
        _tokenIn.forceApprove(address(depositToken_), amount_);
        depositToken_.deposit(amount_, address(this));
    }

    /// @notice Withdraw collateral
    /// @param depositToken_ The deposit token
    /// @param amount_ The amount to withdraw (Use `MAX_UINT256` to withdraw all unlocked collateral)
    /// @return _withdrawn The actual amount withdrawn
    function withdraw(IDepositToken depositToken_, uint256 amount_) external returns (uint256 _withdrawn) {
        if (amount_ == type(uint256).max) {
            amount_ = depositToken_.balanceOf(address(this));
        }

        if (amount_ == 0) return 0;

        (_withdrawn, ) = depositToken_.withdraw({amount_: amount_, to_: address(this)});
    }

    /// @notice Issue
    /// @param debtToken_ The debt token of the synthetic
    /// @param amount_ The amount to issue
    function issue(IDebtToken debtToken_, uint256 amount_) external {
        if (amount_ == 0) return;

        debtToken_.issue(amount_, address(this));
    }

    /// @notice Repay
    /// @param debtToken_ The debt token of the synthetic
    /// @param amount_ The amount to repay (Use `MAX_UINT256` to repay all debt or all balance - which is lower)
    function repay(IDebtToken debtToken_, uint256 amount_) external {
        if (amount_ == type(uint256).max) {
            debtToken_.repayAll(address(this));
        } else {
            if (amount_ == 0) return;
            debtToken_.repay(address(this), amount_);
        }
    }

    function quote(address tokenIn_, address tokenOut_, uint256 amountIn_) external view returns (uint256 _amountOut) {
        return pool.masterOracle().quote(address(tokenIn_), address(tokenOut_), amountIn_);
    }

    /// @dev Quote token to USD (using 18 decimals)
    function quoteTokenToUsd(address tokenIn_, uint256 amount_) external view returns (uint256) {
        // Note: MasterOracle uses 18 decimals for USD
        return pool.masterOracle().quoteTokenToUsd(tokenIn_, amount_);
    }
}

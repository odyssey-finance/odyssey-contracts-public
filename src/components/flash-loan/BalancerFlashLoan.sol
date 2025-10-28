// SPDX-License-Identifier: MIT

pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC3156FlashLender} from "@openzeppelin/contracts/interfaces/IERC3156FlashLender.sol";
import {IERC3156FlashBorrower} from "@openzeppelin/contracts/interfaces/IERC3156FlashBorrower.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ERC3156Lib} from "src/libraries/ERC3156Lib.sol";
import {IVaultMain} from "src/interfaces/external/balancer/vault/IVaultMain.sol";

/// @title The Balancer flash-loan implementation
/// @dev This contract is called by the `FlashLoanExecutor`
contract BalancerFlashLoan is IERC3156FlashLender {
    using SafeERC20 for IERC20;

    IVaultMain public immutable BALANCER_VAULT;

    error InvalidSender();
    error AddressIsNull();
    error CallbackFailed();
    error TokenNotSupported();

    constructor(address balancerVault_) {
        if (balancerVault_ == address(0)) revert AddressIsNull();

        BALANCER_VAULT = IVaultMain(balancerVault_);
    }

    function maxFlashLoan(address token_) public view returns (uint256) {
        return IERC20(token_).balanceOf(address(BALANCER_VAULT));
    }

    /// @inheritdoc IERC3156FlashLender
    function flashFee(address token_, uint256 /*amount_*/) external view returns (uint256) {
        if (maxFlashLoan(address(token_)) == 0) revert TokenNotSupported();

        return 0;
    }

    /// @inheritdoc IERC3156FlashLender
    function flashLoan(
        IERC3156FlashBorrower /*receiver_*/,
        address token_,
        uint256 amount_,
        bytes memory data_
    ) external returns (bool _success) {
        if (maxFlashLoan(address(token_)) < amount_) {
            return false;
        }

        bytes memory _data = abi.encode(token_, data_);

        BALANCER_VAULT.unlock(abi.encodeWithSelector(this.receiveFlashLoan.selector, amount_, _data));

        return true;
    }

    function receiveFlashLoan(uint256 amount_, bytes memory data_) external {
        if (msg.sender != address(BALANCER_VAULT)) revert InvalidSender();

        (IERC20 _token, bytes memory _data) = abi.decode(data_, (IERC20, bytes));

        BALANCER_VAULT.sendTo(_token, address(this), amount_);

        if (
            IERC3156FlashBorrower(address(this)).onFlashLoan(address(this), address(_token), amount_, 0, _data) !=
            ERC3156Lib.CALLBACK_SUCCESS
        ) revert CallbackFailed();

        _token.transfer(address(BALANCER_VAULT), amount_);

        BALANCER_VAULT.settle(_token, amount_);
    }
}

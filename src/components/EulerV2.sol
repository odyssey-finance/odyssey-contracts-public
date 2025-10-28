// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {IERC20, IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {Helpers} from "src/libraries/Helpers.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {IEVault} from "../interfaces/external/euler/evk/IEVault.sol";
import {IEVC} from "../interfaces/external/euler/evc/IEVC.sol";
import {IDistributor} from "../interfaces/external/IMerkl.sol";

/// @title Component delegate calls wrapper
library EulerV2DelegateCalls {
    using Address for address;

    function delegateEnableCollateral(EulerV2 eulerV2_, IEVault eVaultDeposit_, IEVault eVaultBorrow_) internal {
        address(eulerV2_).functionDelegateCall(
            abi.encodeCall(EulerV2.enableCollateral, (eVaultDeposit_, eVaultBorrow_))
        );
    }

    function delegateDeposit(EulerV2 euler_, IEVault eVault_, uint256 assets_) internal returns (uint256 _shares) {
        bytes memory _ret = address(euler_).functionDelegateCall(abi.encodeCall(EulerV2.deposit, (eVault_, assets_)));
        return abi.decode(_ret, (uint256));
    }

    function delegateMint(EulerV2 euler_, IEVault eVault_, uint256 shares_) internal returns (uint256 _assets) {
        bytes memory _ret = address(euler_).functionDelegateCall(abi.encodeCall(EulerV2.mint, (eVault_, shares_)));
        return abi.decode(_ret, (uint256));
    }

    function delegateRedeem(EulerV2 euler_, IEVault eVault_, uint256 shares_) internal returns (uint256 _assets) {
        bytes memory _ret = address(euler_).functionDelegateCall(abi.encodeCall(EulerV2.redeem, (eVault_, shares_)));
        return abi.decode(_ret, (uint256));
    }

    function delegateWithdraw(EulerV2 euler_, IEVault eVault_, uint256 assets_) internal returns (uint256 _shares) {
        bytes memory _ret = address(euler_).functionDelegateCall(abi.encodeCall(EulerV2.withdraw, (eVault_, assets_)));
        return abi.decode(_ret, (uint256));
    }

    function delegateBorrow(EulerV2 euler_, IEVault eVault_, uint256 amount_) internal {
        address(euler_).functionDelegateCall(abi.encodeCall(EulerV2.borrow, (eVault_, amount_)));
    }

    function delegateRepay(EulerV2 euler_, IEVault eVault_, uint256 amount_) internal {
        address(euler_).functionDelegateCall(abi.encodeCall(EulerV2.repay, (eVault_, amount_)));
    }

    function delegateClaimAllRewards(
        EulerV2 eulerV2_,
        bytes memory claimParams_
    ) internal returns (IERC20[] memory _claimedTokens, uint256[] memory _claimedAmounts) {
        bytes memory _ret = address(eulerV2_).functionDelegateCall(
            abi.encodeCall(EulerV2.claimAllRewards, (claimParams_))
        );
        return abi.decode(_ret, (IERC20[], uint256[]));
    }
}

/// @title EulerV2 vault component
/// @dev This contract is meant to be called only by the strategies as a way to extend their capabilities
contract EulerV2 {
    using SafeERC20 for IERC20;

    address constant ISO_4217_USD = address(840);

    IDistributor public immutable REWARD_DISTRIBUTOR;

    error AddressIsNull();
    error PriceError();

    constructor(IDistributor rewardDistributor_) {
        if (address(rewardDistributor_) == address(0)) revert AddressIsNull();
        REWARD_DISTRIBUTOR = rewardDistributor_;
    }

    /// @notice Enter Markets
    /// @param eVaultDeposit_ The Euler deposit vault
    /// @param eVaultBorrow_ The Euler borrow vault
    function enableCollateral(IEVault eVaultDeposit_, IEVault eVaultBorrow_) external {
        IEVC _evc = IEVC(eVaultDeposit_.EVC());
        // enable collateral for deposit vault
        _evc.enableCollateral(address(this), address(eVaultDeposit_));
        // enable controller for borrow vault
        _evc.enableController(address(this), address(eVaultBorrow_));
    }

    /// @notice Deposit
    /// @param eVault_ The Euler vault
    /// @param assets_ The amount of assets to deposit
    /// @return _shares The amount of shares received
    function deposit(IEVault eVault_, uint256 assets_) external returns (uint256 _shares) {
        IERC20 _asset = IERC20(eVault_.asset());
        assets_ = Helpers.amountOrAllBalanceIfMax(_asset, assets_);

        if (assets_ == 0) return 0;

        _asset.forceApprove(address(eVault_), assets_);
        _shares = eVault_.deposit(assets_, address(this));
        _asset.forceApprove(address(eVault_), 0);
    }

    /// @notice Mint
    /// @param eVault_ The Euler vault
    /// @param shares_ The amount of shares to mint
    /// @return _assets The amount of assets minted
    function mint(IEVault eVault_, uint256 shares_) external returns (uint256 _assets) {
        IERC20 _asset = IERC20(eVault_.asset());
        _assets = eVault_.previewMint(shares_);

        if (_assets == 0) return 0;

        _asset.forceApprove(address(eVault_), _assets);
        eVault_.mint(shares_, address(this));
        _asset.forceApprove(address(eVault_), 0);
    }

    /// @notice Redeem
    /// @param eVault_ The Euler vault
    /// @param shares_ The amount of shares to redeem
    /// @return _assets The amount of assets received
    function redeem(IEVault eVault_, uint256 shares_) external returns (uint256 _assets) {
        shares_ = Helpers.amountOrAllBalanceIfMax(IERC20(address(eVault_)), shares_);

        if (shares_ == 0) return 0;

        _assets = eVault_.redeem(shares_, address(this), address(this));
    }

    /// @notice Withdraw
    /// @param eVault_ The Euler vault
    /// @param assets_ The amount of assets to withdraw
    /// @return _shares The amount of shares burnt
    function withdraw(IEVault eVault_, uint256 assets_) external returns (uint256 _shares) {
        if (assets_ == type(uint256).max) {
            assets_ = eVault_.convertToAssets(eVault_.balanceOf(address(this)));
        }

        if (assets_ == 0) return 0;

        _shares = eVault_.withdraw(assets_, address(this), address(this));
    }

    /// @notice Borrow
    /// @param eVault_ The Euler vault
    /// @param amount_ The amount to borrow
    function borrow(IEVault eVault_, uint256 amount_) external {
        if (amount_ == 0) return;

        eVault_.borrow(amount_, address(this));
    }

    /// @notice Repay
    /// @param eVault_ The Euler vault
    /// @param amount_ The amount to repay (Use `MAX_UINT256` to repay all debt or all balance - which is lower)
    function repay(IEVault eVault_, uint256 amount_) external {
        if (amount_ == type(uint256).max) {
            amount_ = eVault_.debtOf(address(this));
        }

        if (amount_ == 0) return;

        IERC20 _underlying = IERC20(eVault_.asset());
        _underlying.forceApprove(address(eVault_), amount_);
        eVault_.repay(amount_, address(this));
        _underlying.forceApprove(address(eVault_), 0);
    }

    /// @notice Claim rewards
    /// @param claimParams_ The encoded claim params
    function claimAllRewards(
        bytes memory claimParams_
    ) external returns (address[] memory _rewardTokens, uint256[] memory _claimedAmounts) {
        if (claimParams_.length == 0) return (_rewardTokens, _claimedAmounts);

        uint256[] memory _claimableAmounts;
        bytes32[][] memory _proofs;
        (_rewardTokens, _claimableAmounts, _proofs) = abi.decode(claimParams_, (address[], uint256[], bytes32[][]));

        uint256 _len = _rewardTokens.length;
        address[] memory _users = new address[](_len);
        for (uint256 i; i < _len; i++) {
            _users[i] = address(this);
        }

        uint256[] memory _balanceBefore = new uint256[](_len);
        for (uint256 i; i < _len; i++) {
            _balanceBefore[i] = IERC20(_rewardTokens[i]).balanceOf(address(this));
        }

        REWARD_DISTRIBUTOR.claim({users: _users, tokens: _rewardTokens, amounts: _claimableAmounts, proofs: _proofs});

        _claimedAmounts = new uint256[](_len);
        for (uint256 i; i < _len; i++) {
            _claimedAmounts[i] = IERC20(_rewardTokens[i]).balanceOf(address(this)) - _balanceBefore[i];
        }
    }

    function collateralFactorOf(IEVault eVaultBorrow_, IEVault eVaultDeposit_) external view returns (uint256) {
        // Note: EulerV2 uses `BPS` unit for collateral factor
        return uint256(eVaultBorrow_.LTVBorrow(address(eVaultDeposit_))) * 1e14;
    }

    function interestRateOf(IEVault eVaultBorrow_) external view returns (uint256) {
        // Note:interest rate per seconds and scaled to 10**27
        return (eVaultBorrow_.interestRate() * 365.25 days) / 1e9;
    }

    function quote(
        IEVault eVault_,
        address tokenIn_,
        address tokenOut_,
        uint256 amountIn_
    ) external view returns (uint256 _amountOut) {
        uint256 _oneTokenIn = 10 ** IERC20Metadata(tokenIn_).decimals();
        uint256 _oneTokenOut = 10 ** IERC20Metadata(tokenOut_).decimals();
        uint256 _tokenInPrice = quoteTokenToUsd(eVault_, tokenIn_, _oneTokenIn);
        uint256 _tokenOutPrice = quoteTokenToUsd(eVault_, tokenOut_, _oneTokenOut);

        if (_tokenInPrice == 0 || _tokenOutPrice == 0) revert PriceError();

        _amountOut = ((_tokenInPrice * amountIn_ * _oneTokenOut) / (_oneTokenIn * _tokenOutPrice));
    }

    /// @dev Quote token to USD (using 18 decimals)
    function quoteTokenToUsd(IEVault eVault_, address token_, uint256 amountIn_) public view returns (uint256) {
        // Note: The Euler oracle uses 18 decimals
        return eVault_.oracle().getQuote(amountIn_, token_, ISO_4217_USD);
    }
}

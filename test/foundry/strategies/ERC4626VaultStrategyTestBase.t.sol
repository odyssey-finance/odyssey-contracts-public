// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {IERC4626} from "@openzeppelin/contracts/interfaces/IERC4626.sol";
import {SwapParams} from "src/strategies/Strategy.sol";
import {DepositStrategyTestBase} from "./DepositStrategyTestBase.t.sol";

abstract contract ERC4626VaultStrategyTestBase is DepositStrategyTestBase {
    bytes positionParams;
    address ERC4626_USDC_VAULT;

    function _open(uint256 amountIn_) internal override {
        bytes memory _pushParams = abi.encode(amountIn_, 0);

        vm.prank(smartAccount);
        position.open(positionParams, _pushParams);
    }

    function _close() internal override {
        uint256 _withdrawAmount = type(uint256).max;

        vm.prank(smartAccount);
        position.close(abi.encode(new SwapParams[](0), ""), abi.encode(_withdrawAmount, 0));
    }

    function _push(uint256 amountIn_) internal override {
        vm.prank(smartAccount);
        position.push(abi.encode(amountIn_, 0));
    }

    function _pull(uint256 withdrawAmount) internal override {
        vm.prank(smartAccount);
        position.pull(abi.encode(withdrawAmount, 0));
    }

    function test_mintExactShare() public virtual {
        // given
        uint256 _shares = 100e18;
        uint256 _assets = IERC4626(ERC4626_USDC_VAULT).convertToAssets(_shares); // [price per share is 1.0]
        deal(address(DEPOSIT_TOKEN), address(position), _assets + 1e6);
        bytes memory _positionParams = abi.encode(abi.encode(address(DEPOSIT_TOKEN), abi.encode(ERC4626_USDC_VAULT)));
        bytes memory _pushParams = abi.encode(0, _shares);

        vm.prank(smartAccount);
        position.open(_positionParams, _pushParams);

        // then
        assertApproxEqRel(position.totalAllocated(), _assets, 0.00000005e18);
        assertEq(IERC4626(ERC4626_USDC_VAULT).balanceOf(address(position)), _shares);
    }

    function test_redeemExactShare() public virtual {
        // given
        uint256 _sharesToMint = 100e18;
        uint256 _assets = IERC4626(ERC4626_USDC_VAULT).convertToAssets(_sharesToMint); // [price per share is 1.0]
        deal(address(DEPOSIT_TOKEN), address(position), _assets + 1e6);
        bytes memory _positionParams = abi.encode(abi.encode(address(DEPOSIT_TOKEN), abi.encode(ERC4626_USDC_VAULT)));
        bytes memory _pushParams = abi.encode(0, _sharesToMint);

        vm.startPrank(smartAccount);
        position.open(_positionParams, _pushParams);

        uint256 _sharesToRedeem = _sharesToMint - 1e18;
        position.pull(abi.encode(0, _sharesToRedeem));

        // then
        uint256 _expectedAllocated = IERC4626(ERC4626_USDC_VAULT).convertToAssets(_sharesToMint - _sharesToRedeem);
        assertApproxEqRel(position.totalAllocated(), _expectedAllocated, 0.00000005e18);
        assertEq(IERC4626(ERC4626_USDC_VAULT).balanceOf(address(position)), _sharesToMint - _sharesToRedeem);
    }
}

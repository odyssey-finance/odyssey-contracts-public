// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {IERC4626} from "@openzeppelin/contracts/interfaces/IERC4626.sol";
import {ERC4626} from "src/components/ERC4626.sol";
import {ERC4626Strategy} from "src/strategies/ERC4626Strategy.sol";
import {MasterOracleMock} from "src/mock/MasterOracleMock.sol";
import {SwapperMock} from "src/mock/SwapperMock.sol";
import {RobinhoodAddresses as Addresses} from "../helpers/RobinhoodAddresses.sol";
import {ERC4626VaultStrategyTestBase} from "../strategies/ERC4626VaultStrategyTestBase.t.sol";

/// @dev Morpho Vault V2 `steakUSDG` (Steakhouse USDG), the largest vault on Robinhood Chain
contract ERC4626VaultStrategyTest is ERC4626VaultStrategyTestBase {
    function _forkSetUp() internal override {
        vm.createSelectFork(vm.envString("ROBINHOOD_FORK_NODE_URL"), vm.envUint("ROBINHOOD_FORK_BLOCK_NUMBER"));
    }

    function _deployStrategyImpl() internal override {
        ERC4626 erc4626 = new ERC4626();
        strategy = new ERC4626Strategy(erc4626);
    }

    function _customSetUp() internal override {
        DEPOSIT_TOKEN = Addresses.USDG;
        ERC4626_USDC_VAULT = address(Addresses.STEAKHOUSE_USDG);
        REWARD_TOKEN = IERC20(address(Addresses.WETH));

        positionParams = abi.encode(abi.encode(address(DEPOSIT_TOKEN), abi.encode(ERC4626_USDC_VAULT)));

        AMOUNT_IN = 5_000e6;

        // This chain has no Metronome MasterOracle deployment
        oracle = new MasterOracleMock();
        swapper = new SwapperMock(oracle);

        MasterOracleMock(address(oracle)).updatePrice(address(DEPOSIT_TOKEN), 1e18);
        MasterOracleMock(address(oracle)).updatePrice(address(REWARD_TOKEN), 3_000e18);

        deal(address(DEPOSIT_TOKEN), address(swapper), 70_000e6);
        deal(address(REWARD_TOKEN), address(swapper), 15e18);
    }

    /// @dev `steakUSDG` is a Morpho Vault V2 and reports `maxDeposit == 0` while still accepting deposits.
    /// Guards against anyone gating our integration on `maxDeposit`, and flags it if the vault ever changes.
    function test_depositsSucceedDespiteZeroMaxDeposit() external {
        IERC4626 _vault = IERC4626(ERC4626_USDC_VAULT);

        assertEq(_vault.maxDeposit(address(position)), 0, "maxDeposit is no longer 0 - revisit this test");

        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open(AMOUNT_IN);

        assertGt(_vault.balanceOf(address(position)), 0, "no vault shares minted");
        assertApproxEqRel(_vault.convertToAssets(_vault.balanceOf(address(position))), AMOUNT_IN, 0.0001e18);
    }

    /// @dev Deposit gates are unset today; a curator enabling one would lock out position contracts
    function test_vaultHasNoDepositGate() external view {
        assertEq(IVaultV2Gates(ERC4626_USDC_VAULT).receiveSharesGate(), address(0));
        assertEq(IVaultV2Gates(ERC4626_USDC_VAULT).receiveAssetsGate(), address(0));
    }
}

interface IVaultV2Gates {
    function receiveSharesGate() external view returns (address);

    function receiveAssetsGate() external view returns (address);
}

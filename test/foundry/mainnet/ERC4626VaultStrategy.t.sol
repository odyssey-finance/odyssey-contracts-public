// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {ERC4626} from "src/components/ERC4626.sol";
import {ERC4626Strategy} from "src/strategies/ERC4626Strategy.sol";
import {MasterOracleMock} from "src/mock/MasterOracleMock.sol";
import {SwapperMock} from "src/mock/SwapperMock.sol";
import {MainnetAddresses as Addresses} from "../helpers/MainnetAddresses.sol";
import {ERC4626VaultStrategyTestBase} from "../strategies/ERC4626VaultStrategyTestBase.t.sol";

contract ERC4626VaultStrategyTest is ERC4626VaultStrategyTestBase {
    function _deployStrategyImpl() internal override {
        ERC4626 erc4626 = new ERC4626();
        strategy = new ERC4626Strategy(swapAggregator, erc4626);
    }

    function _customSetUp() internal override {
        DEPOSIT_TOKEN = Addresses.USDC;
        ERC4626_USDC_VAULT = Addresses.MORPHO_USDC_VAULT;
        REWARD_TOKEN = IERC20(address(Addresses.WETH));

        positionParams = abi.encode(abi.encode(address(DEPOSIT_TOKEN), abi.encode(ERC4626_USDC_VAULT)));

        AMOUNT_IN = 5000e6;
        oracle = new MasterOracleMock();
        swapper = new SwapperMock(oracle);

        MasterOracleMock(address(oracle)).updatePrice(address(DEPOSIT_TOKEN), 0.9926e18);
        MasterOracleMock(address(oracle)).updatePrice(address(REWARD_TOKEN), 3000e18);

        deal(address(DEPOSIT_TOKEN), address(swapper), 70_000e6);
        deal(address(Addresses.WETH), address(swapper), 15e18);
    }
}

// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {IMorpho} from "src/interfaces/external/IMorpho.sol";
import {ISwapper} from "src/interfaces/external/ISwapper.sol";
import {IMasterOracle} from "src/interfaces/external/IMasterOracle.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IEVault} from "src/interfaces/external/euler/evk/IEVault.sol";
import {IPool as IAaveV3Pool, IPoolAddressesProvider, IPoolDataProvider, IIncentivesController} from "src/interfaces/external/IAaveV3.sol";

library BaseAddresses {
    address internal constant NATIVE_TOKEN = 0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE;
    IMorpho internal constant MORPHO = IMorpho(0xBBBBBbbBBb9cC5e90e3b3Af64bdAF62C37EEFFCb);
    ISwapper constant SWAPPER = ISwapper(0xd7c751fA32590451548B100C4f6442F062C9bc8E);

    IPoolAddressesProvider constant AAVE_V3_POOL_ADDRESS_PROVIDER =
        IPoolAddressesProvider(0xe20fCBdBfFC4Dd138cE8b2E6FBb6CB49777ad64D);
    IAaveV3Pool constant AAVE_V3_POOL = IAaveV3Pool(0xA238Dd80C259a72e81d7e4664a9801593F98d1c5);
    IPoolDataProvider constant AAVE_V3_POOL_DATA_PROVIDER =
        IPoolDataProvider(0xC4Fcf9893072d61Cc2899C0054877Cb752587981);
    IIncentivesController constant AAVE_V3_INCENTIVES_CONTROLLER =
        IIncentivesController(0xf9cc4F0D883F1a1eb2c253bdb46c254Ca51E1F44);
    IMasterOracle constant MASTER_ORACLE = IMasterOracle(0x99866a6074ADb027f09c9AF31929dB5941D36DA7);

    // Euler V2
    IEVault constant eUSDC = IEVault(0x0A1a3b5f2041F33522C4efc754a7D096f880eE16);
    IEVault constant eWETH = IEVault(0x859160DB5841E5cfB8D3f144C6b3381A85A4b410);
    IEVault constant ewstETH = IEVault(0x7b181d6509DEabfbd1A23aF1E65fD46E89572609);

    // Tokens
    IERC20 public constant WETH = IERC20(0x4200000000000000000000000000000000000006);
    IERC20 constant USDC = IERC20(0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913);
    IERC20 constant wstETH = IERC20(0xc1CBa3fCea344f92D9239c08C0568f6F2F0ee452);
}

// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IWETH} from "src/interfaces/external/IWETH.sol";
import {IEVault} from "src/interfaces/external/euler/evk/IEVault.sol";
import {IMasterOracle} from "src/interfaces/external/IMasterOracle.sol";
import {IPool as IAaveV3Pool, IPoolAddressesProvider} from "src/interfaces/external/IAaveV3.sol";
import {PositionRegistry} from "src/PositionRegistry.sol";
import {IMasterOracle} from "src/interfaces/external/IMasterOracle.sol";
import {FlashLoanExecutor} from "src/executors/flash-loan/FlashLoanERC7579Executor.sol";
import {IKernelFactory} from "src/interfaces/external/IKernel.sol";
import {ISwapper} from "src/interfaces/external/ISwapper.sol";
import {IVaultMain} from "src/interfaces/external/balancer/vault/IVaultMain.sol";
import {SwapAggregator} from "src/components/SwapAggregator.sol";

library PlasmaAddresses {
    address internal constant NATIVE_TOKEN = 0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE;

    // Tokens
    IWETH public constant WETH = IWETH(0x9895D81bB462A195b4922ED7De0e3ACD007c32CB);
    IERC20 public constant USDT0 = IERC20(0xB8CE59FC3717ada4C02eaDF9682A9e934F625ebb);
    IERC20 public constant weETH = IERC20(0xA3D68b74bF0528fdD07263c60d6488749044914b);

    // Odyssey
    FlashLoanExecutor constant FLASH_LOAN_EXECUTOR =
        FlashLoanExecutor(payable(0x59a9f10497856765201E51d3f7E967Ab0769a6cd));
    PositionRegistry constant POSITION_REGISTRY = PositionRegistry(0xeE156D8ea7b96a5524CcC3CF9283ab85E80E9534);
    SwapAggregator constant SWAP_AGGREGATOR = SwapAggregator(0x62B107f3327667Ee30e153a024e4000a454496A6);

    // AAVE V3
    IPoolAddressesProvider constant AAVE_V3_POOL_ADDRESS_PROVIDER =
        IPoolAddressesProvider(0x061D8e131F26512348ee5FA42e2DF1bA9d6505E9);
    IAaveV3Pool constant AAVE_V3_POOL = IAaveV3Pool(0x925a2A7214Ed92428B5b1B090F80b25700095e12);

    // EulerV2
    address constant EUL = 0xca632FA58397391C750c13F935DAA61AbBe0BaA6;
    IEVault constant eWETH_VAULT = IEVault(0xE220d93e73D22e72Cb3f7B2496B4c2e6DfEd8B72);
    IEVault constant eUSDT0_VAULT = IEVault(0xfeE02E3904DfcF323851163E3b8847952f168b2e);

    // Balancer
    IVaultMain constant BALANCER_VAULT = IVaultMain(0xbA1333333333a1BA1108E8412f11850A5C319bA9);

    // Others
    IMasterOracle constant MASTER_ORACLE = IMasterOracle(0xd31F42cf356e02689d1720B5FFaA6FC7229D255b);
    ISwapper constant SWAPPER = ISwapper(0x4F77CF47e6CbaDDE560e2FcF2862b147cc5399D3);
    IKernelFactory constant KERNEL_FACTORY = IKernelFactory(0x2577507b78c2008Ff367261CB6285d44ba5eF2E9);
    address constant LIFI_DIAMOND = 0x026F252016A7C47CDEf1F05a3Fc9E20C92a49C37;
}

// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IWETH} from "src/interfaces/external/IWETH.sol";
import {ILToken} from "src/interfaces/external/ILayerBank.sol";
import {ICoreExt} from "../interfaces/ILayerBankCoreExt.sol";
import {IMasterOracle} from "src/interfaces/external/IMasterOracle.sol";

library HemiAddresses {
    address internal constant NATIVE_TOKEN = 0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE;

    // Tokens
    IWETH public constant WETH = IWETH(0x4200000000000000000000000000000000000006);
    IERC20 public constant USDC = IERC20(0xad11a8BEb98bbf61dbb1aa0F6d6F2ECD87b35afA);
    IERC20 public constant WBTC = IERC20(0x03C7054BCB39f7b2e5B2c7AcB37583e32D70Cfa3);

    IERC20 public constant msBTC = IERC20(0x1855911ab07ed5Cd056008F409b709DfA9D01183);
    IERC20 public constant msETH = IERC20(0xBF7d0F62B64B23053949B3a88a03da5Bfd35b2E2);

    // LayerBank
    ICoreExt public constant CORE = ICoreExt(0x16B3A05f1adaCa8F028AAd7C5B0475cC512a0619);
    address public constant LAB = 0x5913E3074259269fB45b5920986AAd23C6DD1457;
    ILToken public constant lETH = ILToken(0x46ADc4bcd803821Ae3B30da7533Bde2D72236697);
    ILToken public constant lWBTC = ILToken(0xEAf3bA0dad9F63C05E8Db834bFd15aC3585613Cb);

    // Others
    IMasterOracle constant MASTER_ORACLE = IMasterOracle(0x19382707d5a47E74f60053b652Ab34b6e30Febad);
}

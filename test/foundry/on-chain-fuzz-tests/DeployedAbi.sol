// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {Execution} from "kernel/types/Structs.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";

/// @dev ABI shims matching the DEPLOYED mainnet contracts (FlashLoanExecutor `0xFc57…` / strategy id 10).
///      The current working-tree `src` uses an 8-field `SwapParams` and different strategy signatures;
///      encoding against it would hit the deployed executor's fallback (`SenderIsNotValidComponent`).
///      On-chain tests therefore encode against the deployed ABI via these local shims.

/// @dev 6-field `SwapParams` of the deployed contracts.
struct SwapParamsV {
    uint8 executorIndex;
    address tokenIn;
    address tokenOut;
    uint256 amountIn;
    address receiver;
    bytes callData;
}

/// @dev Minimal interface matching the deployed FlashLoanExecutor ABI (start selector 0x090b1e68).
interface IFlashLoanExecutorV {
    function start(
        address borrowToken,
        uint256 borrowAmount,
        address beneficiary,
        SwapParamsV calldata zapInParams,
        Execution[] calldata executions,
        address refundAddress
    ) external;

    function getRepayAmount(address token, uint256 amount) external view returns (uint256);
}

/// @dev Deployed borrow strategy functions whose signatures differ from the working-tree `src`.
interface IBorrowStrategyV {
    function repay(bytes calldata repayParams) external;

    function repayAndWithdraw(bytes calldata pullParams) external;
}

/// @dev `vm.setEvmVersion` isn't declared by the vendored forge-std
interface IVmEvmVersion {
    function setEvmVersion(string calldata evm) external;
}

library DeployedAbi {
    /// @dev Deployed mainnet FlashLoanERC7579Executor (see `deployments/mainnet` on `main`).
    address internal constant FLASH_LOAN_EXECUTOR = 0xFc57085e4Af60bB7e0041B240D570B4750baa60d;

    /// @dev Deployed `transferOut` signature (6-field `SwapParams`).
    string internal constant TRANSFER_OUT_SIGNATURE =
        "transferOut(address,address,uint256,(uint8,address,address,uint256,address,bytes))";

    /// @dev Deployed `close` signature: close(bytes claimParams, bytes pullParams).
    string internal constant CLOSE_SIGNATURE = "close(bytes,bytes)";

    /// @dev Empty claim params for `close`: abi.encode(SwapParams[], bytes) — no rewards to claim.
    function emptyClaimParams() internal pure returns (bytes memory) {
        return abi.encode(new SwapParamsV[](0), bytes(""));
    }

    /// @dev Mainnet runs Osaka (Fusaka) and some aggregator routes use its opcodes, while the project
    ///      compiles/tests for Prague. Call right after forking mainnet at the latest block.
    function useMainnetEvmVersion(address vm_) internal {
        IVmEvmVersion(vm_).setEvmVersion("osaka");
    }

    /// @dev The deployed SwapAggregator exposes `EXECUTOR_<i>()` getters only (no `getExecutor`).
    function executorOf(address swapAggregator_, uint8 index_) internal view returns (address) {
        bytes memory _ret = Address.functionStaticCall(
            swapAggregator_,
            abi.encodeWithSignature(string.concat("EXECUTOR_", Strings.toString(index_), "()"))
        );
        return abi.decode(_ret, (address));
    }
}

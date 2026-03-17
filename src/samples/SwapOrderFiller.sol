// // SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

// import {IUniswapV2Router} from "./interfaces/IUniswapV2Router.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SwapOrderExecutor} from "src/executors/advanced-transactions/SwapOrderExecutor.sol";
import {SwapAggregator, SwapAggregatorDelegateCalls, SwapParams} from "../components/SwapAggregator.sol";
import {ISwapper} from "../interfaces/external/ISwapper.sol";
import {IWETH} from "../interfaces/external/IWETH.sol";

error AddressIsNull();
error CallerIsNotExecutor();
error InvalidSwapParams();

struct AdditionalData {
    IERC20 tokenIn;
    uint256 amountIn;
    IERC20 tokenOut;
    uint256 amountOutMin;
}

// TODO: emit event
contract SwapOrderFiller {
    using SafeERC20 for IERC20;
    using SwapAggregatorDelegateCalls for SwapAggregator;

    address internal constant NATIVE_TOKEN = 0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE;

    SwapOrderExecutor public immutable executor;
    SwapAggregator public immutable swapAggregator;
    IWETH public immutable WETH;

    error NotEnoughIncentive();

    constructor(SwapOrderExecutor executor_, SwapAggregator swapAggregator_, IWETH WETH_) {
        if (address(executor_) == address(0) || address(swapAggregator_) == address(0)) revert AddressIsNull();
        executor = executor_;
        swapAggregator = swapAggregator_;
        WETH = WETH_;
    }

    function fill(
        SwapOrderExecutor.Order memory order_,
        SwapParams memory swapParams_,
        uint256 _minSurplusFromSwap
    ) external returns (uint256 _profitFromOrder) {
        AdditionalData memory _additionalData = abi.decode(order_.additionalData, (AdditionalData));

        executor.fill(order_, abi.encode(order_.smartAccount, swapParams_, _additionalData));

        SwapOrderExecutor.Incentive memory _incentive = order_.incentive;
        address _caller = msg.sender;
        if (address(_incentive.token) != address(0)) {
            _transferAsset(_incentive.token, _caller, _incentive.amount);
        }

        uint256 _transferredAsset = _transferAsset(_additionalData.tokenOut, _caller, type(uint256).max);
        if (_transferredAsset < _minSurplusFromSwap) revert NotEnoughIncentive();

        return _transferredAsset;
    }

    function callback(bytes memory data_) external {
        if (msg.sender != address(executor)) revert CallerIsNotExecutor();
        (address _smartAccount, SwapParams memory _swapParams, AdditionalData memory _additionalData) = abi.decode(
            data_,
            (address, SwapParams, AdditionalData)
        );

        if (address(_additionalData.tokenIn) == NATIVE_TOKEN && _swapParams.tokenIn == WETH) {
            WETH.deposit{value: address(this).balance}();
        }

        swapAggregator.delegateSwap(_swapParams);

        if (address(_additionalData.tokenOut) == NATIVE_TOKEN && _swapParams.tokenOut == WETH) {
            WETH.withdraw(WETH.balanceOf(address(this)));
        }

        _transferAsset(_additionalData.tokenOut, _smartAccount, _additionalData.amountOutMin);
    }

    function _transferAsset(IERC20 _asset, address _receiver, uint256 _amount) internal returns (uint256) {
        if (address(_asset) == NATIVE_TOKEN) {
            if (_amount == type(uint256).max) {
                _amount = address(this).balance;
            }
            (bool success, ) = _receiver.call{value: _amount}("");
            require(success, "Transfer failed");
        } else {
            if (_amount == type(uint256).max) {
                _amount = IERC20(_asset).balanceOf(address(this));
            }
            IERC20(_asset).safeTransfer(_receiver, _amount);
        }
        return _amount;
    }

    receive() external payable {}
}

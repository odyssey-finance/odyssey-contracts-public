// SPDX-License-Identifier: MIT

pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC3156FlashLender} from "@openzeppelin/contracts/interfaces/IERC3156FlashLender.sol";
import {IERC3156FlashBorrower} from "@openzeppelin/contracts/interfaces/IERC3156FlashBorrower.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ERC3156Lib} from "src/libraries/ERC3156Lib.sol";
import {IUniswapV2Callee, IUniswapV2Factory, IUniswapV2Pair, IUniswapV2Router} from "src/interfaces/external/IUniswapV2.sol";

/// @title The Uniswap V2 flash-loan implementation
/// @dev This contract is called by the `FlashLoanExecutor`
/// @dev The flash loan logic mustn't perform a swap using the same pair as flash loan otherwise transaction will revert
contract UniswapV2FlashLoan is IERC3156FlashLender, IUniswapV2Callee {
    using SafeERC20 for IERC20;

    IUniswapV2Factory public immutable FACTORY;
    IUniswapV2Router public immutable ROUTER;

    address public immutable PRIMARY_TOKEN_B;
    address public immutable SECONDARY_TOKEN_B;

    error AddressIsNull();
    error InvalidSender();
    error InvalidInitiator();
    error CallbackFailed();
    error TokenNotSupported();
    error SingleTokenOnly();

    constructor(IUniswapV2Router router_, address secondaryTokenB_) {
        if (address(router_) == address(0)) revert AddressIsNull();
        if (address(secondaryTokenB_) == address(0)) revert AddressIsNull();

        ROUTER = router_;
        FACTORY = IUniswapV2Factory(router_.factory());
        PRIMARY_TOKEN_B = router_.WETH();
        SECONDARY_TOKEN_B = secondaryTokenB_;
    }

    /// @inheritdoc IERC3156FlashLender
    function maxFlashLoan(address token_) external view returns (uint256) {
        IUniswapV2Pair _pair = _pickPair(token_);

        if (address(_pair) == address(0)) return 0;

        (uint112 _r0, uint112 _r1, ) = _pair.getReserves();

        return token_ == _pair.token0() ? _r0 : _r1;
    }

    /// @inheritdoc IERC3156FlashLender
    function flashFee(address token_, uint256 amount_) external view returns (uint256) {
        IUniswapV2Pair _pair = _pickPair(token_);

        if (address(_pair) == address(0)) revert TokenNotSupported();

        return ((amount_ * 3) / 997) + 1;
    }

    /// @inheritdoc IERC3156FlashLender
    function flashLoan(
        IERC3156FlashBorrower /*receiver*/,
        address token_,
        uint256 amount_,
        bytes memory data_
    ) public returns (bool _success) {
        IUniswapV2Pair _pair = _pickPair(token_);
        if (address(_pair) == address(0)) revert TokenNotSupported();

        if (data_.length == 0) data_ = hex"00"; // if data.length == 0, callback won't be triggered

        uint256 amount0;
        uint256 amount1;

        if (_pair.token0() == token_) {
            amount0 = amount_;
        } else {
            amount1 = amount_;
        }

        _pair.swap({amount0Out: amount0, amount1Out: amount1, to: address(this), data: data_});

        return true;
    }

    function uniswapV2Call(address initiator_, uint amount0_, uint amount1_, bytes calldata data_) external {
        if (initiator_ != address(this)) revert InvalidInitiator();
        if ((amount0_ > 0 && amount1_ > 0) || amount0_ + amount1_ == 0) revert SingleTokenOnly();

        address token0 = IUniswapV2Pair(msg.sender).token0();
        address token1 = IUniswapV2Pair(msg.sender).token1();

        if (msg.sender != FACTORY.getPair(token0, token1)) revert InvalidSender();

        address _token;
        uint256 _amount;

        if (amount0_ > 0) {
            _token = token0;
            _amount = amount0_;
        } else {
            _token = token1;
            _amount = amount1_;
        }

        uint256 fee = ((_amount * 3) / 997) + 1;

        if (
            IERC3156FlashBorrower(address(this)).onFlashLoan(initiator_, address(_token), _amount, fee, data_) !=
            ERC3156Lib.CALLBACK_SUCCESS
        ) revert CallbackFailed();

        IERC20(_token).safeTransfer(msg.sender, _amount + fee);
    }

    /// @dev Pick a pair.
    /// Picks TOKEN:WETH if TOKEN != WETH, otherwise uses a blue chip token to form a pair
    function _pickPair(address token_) private view returns (IUniswapV2Pair _pair) {
        address _tokenB = token_ != PRIMARY_TOKEN_B ? PRIMARY_TOKEN_B : SECONDARY_TOKEN_B;
        _pair = IUniswapV2Pair(FACTORY.getPair(token_, _tokenB));
    }
}

// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SwapAggregator, SwapParams} from "src/components/SwapAggregator.sol";
import {RobinhoodAddresses as Addresses} from "../helpers/RobinhoodAddresses.sol";

/// @dev Validates the proposed SwapAggregator redeploy: LI.FI in executor slot 2, routing a real
/// USDG -> USDe swap. Calldata is a live quote pinned to the fork block below.
contract SwapAggregatorLiFiTest is Test {
    address constant LIFI_DIAMOND = 0xB477751B76CF82d00a686A1232f5fCD772414Af3;
    uint256 constant AMOUNT_IN = 10_000e6;
    uint256 constant MIN_OUT = 9876e18;

    bytes constant LIFI_CALLDATA =
        hex"5fd9ae2e9b2f7569812c216497dc5528478df80e42768385eda8bbaec6f3ee332fe82a5200000000000000000000000000000000000000000000000000000000000000c000000000000000000000000000000000000000000000000000000000000001000000000000000000000000007fa9385be102ac3eac297483dd6233d62b3e1496000000000000000000000000000000000000000000000217628a4bf97a4fdc30000000000000000000000000000000000000000000000000000000000000016000000000000000000000000000000000000000000000000000000000000000086c6966692d617069000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000002a30783030303030303030303030303030303030303030303030303030303030303030303030303030303000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000200000000000000000000000000000000000000000000000000000000000000400000000000000000000000000000000000000000000000000000000000000200000000000000000000000000f4bffe4dfc693f37715a47c15bda8af9ed8f7cf1000000000000000000000000f4bffe4dfc693f37715a47c15bda8af9ed8f7cf10000000000000000000000005fc5360d0400a0fd4f2af552add042d716f1d1680000000000000000000000005fc5360d0400a0fd4f2af552add042d716f1d16800000000000000000000000000000000000000000000000000000002540be40000000000000000000000000000000000000000000000000000000000000000e0000000000000000000000000000000000000000000000000000000000000000100000000000000000000000000000000000000000000000000000000000000a4332d746b0000000000000000000000005fc5360d0400a0fd4f2af552add042d716f1d16800000000000000000000000000000000000000000000000000000000000000400000000000000000000000000000000000000000000000000000000000000001000000000000000000000000c06ebbefd94032b85424d51906e2a335efae264b00000000000000000000000000000000000000000000000000000000017d784000000000000000000000000000000000000000000000000000000000000000000000000000000000603206d6105217dd972e4ab30676a220ca393346000000000000000000000000603206d6105217dd972e4ab30676a220ca3933460000000000000000000000005fc5360d0400a0fd4f2af552add042d716f1d1680000000000000000000000005d3a1ff2b6bab83b63cd9ad0787074081a52ef3400000000000000000000000000000000000000000000000000000002528e6bc000000000000000000000000000000000000000000000000000000000000000e0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000c33f0bde2550912ca37ff95caf25366ef16fc2e655b78a165d125f000000000000000000000002528e6bc00000000000000217628a4bf97a4e8214062ca37ff95caf25366ef16fc2e655b78a165d125fb477751b76cf82d00a686a1232f5fcd772414af35fc5360d0400a0fd4f2af552add042d716f1d1685d3a1ff2b6bab83b63cd9ad0787074081a52ef3448a097df16c7844a33b1c3d11ab353457846e13f691237472e29087e9c18be45a1dd34d0598a6e4245050204f93a872fea92e31b900301ff0000000000000000000000000000000000000000000000000000000000";

    SwapAggregator swapAggregator;

    function setUp() public {
        vm.createSelectFork(vm.envString("ROBINHOOD_FORK_NODE_URL"), 41828888);

        // Same constructor args as the updated deploy script
        swapAggregator = new SwapAggregator(
            Addresses.ONE_INCH,
            Addresses.MATCHA_ALLOWANCE_HOLDER,
            LIFI_DIAMOND,
            address(0),
            address(0),
            address(0),
            address(0)
        );
    }

    function test_executorSlotsMatchDeployScript() external view {
        assertEq(swapAggregator.EXECUTOR_0(), Addresses.ONE_INCH);
        assertEq(swapAggregator.EXECUTOR_1(), Addresses.MATCHA_ALLOWANCE_HOLDER);
        assertEq(swapAggregator.EXECUTOR_2(), LIFI_DIAMOND);
        assertEq(swapAggregator.EXECUTOR_3(), address(0));
        assertEq(swapAggregator.EXECUTOR_4(), address(0));
        assertEq(swapAggregator.EXECUTOR_5(), address(0));
        assertEq(swapAggregator.EXECUTOR_6(), address(0));
    }

    /// @dev The aggregator is delegatecalled by strategies, so tokens sit in the *caller's* context.
    function test_swapThroughLiFiSlot() external {
        deal(address(Addresses.USDG), address(this), AMOUNT_IN);
        uint256 _before = Addresses.USDe.balanceOf(address(this));

        (bool _ok, bytes memory _ret) = address(swapAggregator)
            .delegatecall(
                abi.encodeCall(
                    SwapAggregator.swap,
                    SwapParams({
                        executorIndex: 2, // LI.FI
                        tokenIn: Addresses.USDG,
                        tokenOut: Addresses.USDe,
                        amountIn: AMOUNT_IN,
                        amountOutMin: MIN_OUT,
                        receiver: address(this),
                        refundAddress: address(this),
                        callData: LIFI_CALLDATA
                    })
                )
            );
        if (!_ok) {
            assembly {
                revert(add(_ret, 32), mload(_ret))
            }
        }

        (uint256 _amountIn, uint256 _amountOut) = abi.decode(_ret, (uint256, uint256));
        emit log_named_decimal_uint("USDe out", _amountOut, 18);
        assertEq(_amountIn, AMOUNT_IN, "aggregator must consume exactly amountIn");
        assertGe(_amountOut, MIN_OUT, "below quoted minimum");
        assertEq(Addresses.USDe.balanceOf(address(this)) - _before, _amountOut);
    }
}

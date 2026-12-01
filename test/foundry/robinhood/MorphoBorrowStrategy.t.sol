// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {Morpho} from "src/components/Morpho.sol";
import {Id} from "src/interfaces/external/IMorpho.sol";
import {MorphoBorrowStrategy} from "src/strategies/MorphoBorrowStrategy.sol";
import {FlashLoanExecutor} from "src/executors/flash-loan/FlashLoanExecutor.sol";
import {SwapperMock} from "src/mock/SwapperMock.sol";
import {MasterOracleMock} from "src/mock/MasterOracleMock.sol";
import {RobinhoodAddresses as Addresses} from "../helpers/RobinhoodAddresses.sol";
import {RobinhoodTestHelper} from "../helpers/RobinhoodTestHelper.sol";
import {MorphoBorrowStrategyTestBase} from "../strategies/MorphoBorrowStrategyTestBase.t.sol";

/// @dev USDe collateral / USDG loan — the deepest Morpho market on Robinhood Chain (91.5% lltv)
contract MorphoBorrowStrategyTest is MorphoBorrowStrategyTestBase {
    Morpho morpho;

    function _forkSetUp() internal override {
        vm.createSelectFork(vm.envString("ROBINHOOD_FORK_NODE_URL"), vm.envUint("ROBINHOOD_FORK_BLOCK_NUMBER"));
    }

    function _deployStrategyImpl() internal override {
        morpho = new Morpho(Addresses.MORPHO);
        strategy = new MorphoBorrowStrategy(morpho);
    }

    function _getFlashLenders() internal override returns (FlashLoanExecutor.FlashLender[] memory) {
        return RobinhoodTestHelper.prepareFlashLenders();
    }

    function _assertMarketParams(uint256 collateralFactor_, uint256 interestRate_) internal view override {
        assertEq(collateralFactor_, 0.915e18);
        assertApproxEqAbs(interestRate_, 0.04e18, 0.02e18);
    }

    function _customSetUp() internal override {
        MARKET_ID = Addresses.MORPHO_MARKET_USDe_USDG;

        DEPOSIT_TOKEN = Addresses.USDe;
        BORROW_TOKEN = Addresses.USDG;

        AMOUNT_IN = 100_000e18;
        LEVERAGE_X = 1.5e18;

        // This chain has no Metronome MasterOracle deployment; both legs are ~$1 stables
        MasterOracleMock _oracle = new MasterOracleMock();
        _oracle.updatePrice(address(Addresses.USDe), 1e18);
        _oracle.updatePrice(address(Addresses.USDG), 1e18);
        oracle = _oracle;

        swapper = new SwapperMock(oracle);

        deal(address(DEPOSIT_TOKEN), address(swapper), 1_000_000e18);
        deal(address(BORROW_TOKEN), address(swapper), 1_000_000e6);
    }

    function test_marketIsTheExpectedOne() external view {
        (address _collateralToken, address _borrowToken) = morpho.getTokens(
            Id.wrap(Addresses.MORPHO_MARKET_USDe_USDG)
        );

        assertEq(_collateralToken, address(Addresses.USDe));
        assertEq(_borrowToken, address(Addresses.USDG));
    }
}

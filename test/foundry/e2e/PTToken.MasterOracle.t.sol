// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Constants} from "../helpers/Constants.sol";
import {MainnetAddresses} from "../helpers/MainnetAddresses.sol";
import {PositionRegistry} from "src/PositionRegistry.sol";
import {PerformanceFeePolicy} from "src/fees/PerformanceFeePolicy.sol";
import {MorphoBorrowStrategy} from "src/strategies/MorphoBorrowStrategy.sol";
import {Morpho} from "src/components/Morpho.sol";
import {Id, IOracle} from "src/interfaces/external/IMorpho.sol";
import {IMasterOracle} from "src/interfaces/external/IMasterOracle.sol";

/// @dev Quotes `borrowToken -> collateral` using a Morpho-like price (collateral price in borrow token, scaled by 1e36)
contract MasterOracleQuoteMock {
    uint256 public price;
    bool public shouldRevert;

    function setPrice(uint256 price_) external {
        price = price_;
    }

    function setShouldRevert(bool shouldRevert_) external {
        shouldRevert = shouldRevert_;
    }

    function quote(address, address, uint256 amountIn_) external view returns (uint256) {
        require(!shouldRevert, "oracle-reverted");
        return (amountIn_ * 1e36) / price;
    }
}

contract PTTokenMasterOracle_Test is Test {
    // Morpho PT_srUSDe_15JAN2026:USDC market on eth-mainnet
    bytes32 constant MARKET_ID = 0x79B4E55CEF9E7C214B5CC965E1984229ADA26A66051E35366A75C4D92B776735;

    IERC20 constant DEPOSIT_TOKEN = MainnetAddresses.PT_srUSDe_15JAN2026;
    IERC20 constant BORROW_TOKEN = MainnetAddresses.USDC;

    uint256 constant DEPOSIT_AMOUNT = 10_000e18;
    uint256 constant BORROW_AMOUNT = 5_000e6;

    address alice = makeAddr("alice");
    address feeCollector = makeAddr("feeCollector");

    PositionRegistry positionRegistry;
    Morpho morpho;
    uint256 strategyId;
    uint256 salt;
    MorphoBorrowStrategy position;
    MasterOracleQuoteMock masterOracle;

    function setUp() public {
        vm.createSelectFork(vm.envString("FORK_NODE_URL"), 23990220);

        PositionRegistry positionRegistryImpl = new PositionRegistry();
        ERC1967Proxy positionRegistryProxy = new ERC1967Proxy(
            address(positionRegistryImpl),
            abi.encodeWithSelector(PositionRegistry.initialize.selector, address(this), feeCollector)
        );
        positionRegistry = PositionRegistry(address(positionRegistryProxy));

        PerformanceFeePolicy performanceFeePolicy = new PerformanceFeePolicy();
        vm.store(address(performanceFeePolicy), Constants.INITIALIZABLE_STORAGE, bytes32(uint256(0)));
        performanceFeePolicy.initialize({performanceFee_: 0.1e18, depositFee_: 0, withdrawFee_: 0});

        morpho = new Morpho(MainnetAddresses.MORPHO);
        MorphoBorrowStrategy strategy = new MorphoBorrowStrategy(morpho);
        strategyId = positionRegistry.addStrategy(address(strategy), address(performanceFeePolicy));

        // Simulates market pricing PT 3% higher than Morpho's linear oracle (i.e., debt worth less PT)
        uint256 _morphoPrice = IOracle(MainnetAddresses.MORPHO.idToMarketParams(Id.wrap(MARKET_ID)).oracle).price();
        masterOracle = new MasterOracleQuoteMock();
        masterOracle.setPrice((_morphoPrice * 1.03e18) / 1e18);
        positionRegistry.updateMasterOracle(IMasterOracle(address(masterOracle)));
    }

    function _open() internal {
        position = MorphoBorrowStrategy(positionRegistry.deployPosition(alice, strategyId, salt++));

        deal(address(DEPOSIT_TOKEN), address(position), DEPOSIT_AMOUNT);
        vm.prank(alice);
        position.open(address(DEPOSIT_TOKEN), abi.encode(MARKET_ID), DEPOSIT_AMOUNT, BORROW_AMOUNT);
    }

    function _close() internal {
        deal(address(BORROW_TOKEN), address(position), BORROW_AMOUNT * 2);
        vm.prank(alice);
        position.close(abi.encode(type(uint256).max, type(uint256).max));
    }

    function _morphoDebtInCollateral() internal view returns (uint256) {
        return morpho.borrowedInCollateralValue(Id.wrap(MARKET_ID), address(position));
    }

    function _marketDebtInCollateral() internal view returns (uint256) {
        return masterOracle.quote(address(BORROW_TOKEN), address(DEPOSIT_TOKEN), position.borrowedAmount());
    }

    function test_updateMasterOracle_onlyRegistryOwner() external {
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(OwnableUpgradeable.OwnableUnauthorizedAccount.selector, alice));
        positionRegistry.updateMasterOracle(IMasterOracle(address(0)));

        positionRegistry.updateMasterOracle(IMasterOracle(address(0)));
        assertEq(address(positionRegistry.masterOracle()), address(0));
    }

    function test_updateUsingMasterOracle_onlyRegistryOwner() external {
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(OwnableUpgradeable.OwnableUnauthorizedAccount.selector, alice));
        positionRegistry.updateUsingMasterOracle(address(DEPOSIT_TOKEN), strategyId, true);
    }

    function test_totalAllocated_notEnabled_usesMorphoOracle() external {
        _open();

        assertEq(position.totalAllocated(), DEPOSIT_AMOUNT - _morphoDebtInCollateral());
    }

    function test_totalAllocated_enabledForCollateral_usesMarketPricingForAccountingOnly() external {
        _open();
        uint256 _ltvWithMorphoOracle = position.ltv();
        uint256 _healthFactorWithMorphoOracle = position.healthFactor();
        uint256 _allocatedWithMorphoOracle = position.totalAllocated();
        _close();

        positionRegistry.updateUsingMasterOracle(address(DEPOSIT_TOKEN), strategyId, true);
        _open();

        assertEq(position.totalAllocated(), DEPOSIT_AMOUNT - _marketDebtInCollateral());
        assertGt(position.totalAllocated(), _allocatedWithMorphoOracle);

        // The first snapshot is taken with the market pricing
        (uint256 _latestTotalAllocated, ) = position.latest();
        assertEq(_latestTotalAllocated, position.totalAllocated());

        // Lending views keep using Morpho's oracle
        assertEq(position.ltv(), _ltvWithMorphoOracle);
        assertEq(position.healthFactor(), _healthFactorWithMorphoOracle);
    }

    function test_totalAllocated_enabledForBorrowToken_usesMorphoOracle() external {
        positionRegistry.updateUsingMasterOracle(address(BORROW_TOKEN), strategyId, true);
        _open();

        assertEq(position.totalAllocated(), DEPOSIT_AMOUNT - _morphoDebtInCollateral());
    }

    function test_totalAllocated_enabledForAnotherStrategy_usesMorphoOracle() external {
        uint256 _anotherStrategyId = positionRegistry.addStrategy(
            address(new MorphoBorrowStrategy(morpho)),
            positionRegistry.feePolicyOf(strategyId)
        );
        positionRegistry.updateUsingMasterOracle(address(DEPOSIT_TOKEN), _anotherStrategyId, true);
        _open();

        assertEq(position.totalAllocated(), DEPOSIT_AMOUNT - _morphoDebtInCollateral());
    }

    function test_totalAllocated_enabledWithoutRegistryOracle_usesMorphoOracle() external {
        positionRegistry.updateUsingMasterOracle(address(DEPOSIT_TOKEN), strategyId, true);
        positionRegistry.updateMasterOracle(IMasterOracle(address(0)));
        _open();

        assertEq(position.totalAllocated(), DEPOSIT_AMOUNT - _morphoDebtInCollateral());
    }

    function test_totalAllocated_enabledForExistingPosition() external {
        _open();
        uint256 _allocatedBefore = position.totalAllocated();
        assertEq(position.getUpdatedPendingFees(), 0);

        positionRegistry.updateUsingMasterOracle(address(DEPOSIT_TOKEN), strategyId, true);

        uint256 _allocatedAfter = position.totalAllocated();
        assertEq(_allocatedAfter, DEPOSIT_AMOUNT - _marketDebtInCollateral());
        assertGt(_allocatedAfter, _allocatedBefore);
        // Switching pricing is accounted as a gain (performance fee)
        assertEq(position.getUpdatedPendingFees(), ((_allocatedAfter - _allocatedBefore) * 0.1e18) / 1e18);

        positionRegistry.updateUsingMasterOracle(address(DEPOSIT_TOKEN), strategyId, false);
        assertEq(position.totalAllocated(), _allocatedBefore);
    }

    function test_totalAllocated_marketPriceChangeIsAccounted() external {
        positionRegistry.updateUsingMasterOracle(address(DEPOSIT_TOKEN), strategyId, true);
        _open();
        uint256 _allocatedBefore = position.totalAllocated();

        masterOracle.setPrice((masterOracle.price() * 1.01e18) / 1e18);

        uint256 _allocatedAfter = position.totalAllocated();
        assertGt(_allocatedAfter, _allocatedBefore);
        assertEq(position.getUpdatedPendingFees(), ((_allocatedAfter - _allocatedBefore) * 0.1e18) / 1e18);
    }

    function test_totalAllocated_masterOracleReverts_reverts() external {
        positionRegistry.updateUsingMasterOracle(address(DEPOSIT_TOKEN), strategyId, true);
        _open();
        masterOracle.setShouldRevert(true);

        vm.expectRevert("oracle-reverted");
        position.totalAllocated();
    }

    function test_close_usingMasterOracle() external {
        positionRegistry.updateUsingMasterOracle(address(DEPOSIT_TOKEN), strategyId, true);
        _open();

        _close();
        assertFalse(position.isOpen());
    }
}

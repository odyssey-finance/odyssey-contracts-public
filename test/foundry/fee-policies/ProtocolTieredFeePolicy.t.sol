// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {Test, console2} from "forge-std/Test.sol";
import {ProtocolTieredFeePolicy} from "src/fees/ProtocolTieredFeePolicy.sol";
import {Constants} from "../helpers/Constants.sol";
import {MainnetAddresses as Addresses} from "../helpers/MainnetAddresses.sol";

contract PositionMock {
    uint256 public latestTvl;
    uint256 public totalAllocated;
    address public asset;
    address public borrowToken;

    function latest() external view returns (uint256 _tvl, uint256 _timestamp) {
        return (latestTvl, 0);
    }

    function setLatestTvl(uint256 latestTvl_) external {
        latestTvl = latestTvl_;
    }

    function setTotalAllocated(uint256 totalAllocated_) external {
        totalAllocated = totalAllocated_;
    }

    function setAsset(address asset_) external {
        asset = asset_;
    }

    function setBorrowToken(address borrowToken_) external {
        borrowToken = borrowToken_;
    }
}

contract ProtocolTieredFeePolicy_Test is Test {
    address alice = address(0xA);

    PositionMock position;
    ProtocolTieredFeePolicy feePolicy;

    function setUp() public {
        vm.createSelectFork(vm.envString("FORK_NODE_URL"), vm.envUint("FORK_BLOCK_NUMBER"));

        address[] memory _vesperPools = new address[](2);
        _vesperPools[0] = address(Addresses.vaUSDC);
        _vesperPools[1] = address(Addresses.vaETH);

        feePolicy = new ProtocolTieredFeePolicy();
        vm.store(address(feePolicy), Constants.INITIALIZABLE_STORAGE, bytes32(uint256(0)));
        feePolicy.initialize({
            metronomePool_: address(Addresses.SYNTH_POOL),
            vesperPools_: _vesperPools,
            performanceFeeTiers_: [uint256(0.02e18), uint256(0.04e18), uint256(0.06e18), uint256(0.1e18)],
            depositFee_: 0.01e18,
            withdrawFee_: 0.02e18
        });

        position = new PositionMock();
        position.setLatestTvl(1_000e18);
    }

    function test_quoteAllocatedInFee_when_using_none() public {
        // given
        position.setAsset(address(Addresses.WETH));
        position.setBorrowToken(address(Addresses.DAI));

        vm.startPrank(address(position));

        // w/ loss
        position.setTotalAllocated(position.latestTvl() - 50e18 + 100e18); // 50 loss + 100 amount in
        assertEq(feePolicy.quoteAllocatedInFee(100e18), 1e18);

        // w/ profit
        position.setTotalAllocated(position.latestTvl() + 100e18 + 100e18); // 100 profit + 100 amount in
        assertEq(feePolicy.quoteAllocatedInFee(100e18), 10e18 + 1e18);

        vm.stopPrank();
    }

    function test_quoteAllocatedInFee_when_using_only_vesper() public {
        // given
        position.setAsset(address(Addresses.vaUSDC));
        position.setBorrowToken(address(Addresses.DAI));

        vm.startPrank(address(position));

        // w/ loss
        position.setTotalAllocated(position.latestTvl() - 50e18 + 100e18); // 50 loss + 100 amount in
        assertEq(feePolicy.quoteAllocatedInFee(100e18), 1e18);

        // w/ profit
        position.setTotalAllocated(position.latestTvl() + 100e18 + 100e18); // 100 profit + 100 amount in
        assertEq(feePolicy.quoteAllocatedInFee(100e18), 4e18 + 1e18);

        vm.stopPrank();
    }

    function test_quoteAllocatedInFee_when_using_only_metronome() public {
        // given
        position.setAsset(address(Addresses.WETH));
        position.setBorrowToken(address(Addresses.msUSD));

        vm.startPrank(address(position));

        // w/ loss
        position.setTotalAllocated(position.latestTvl() - 50e18 + 100e18); // 50 loss + 100 amount in
        assertEq(feePolicy.quoteAllocatedInFee(100e18), 1e18);

        // w/ profit
        position.setTotalAllocated(position.latestTvl() + 100e18 + 100e18); // 100 profit + 100 amount in
        assertEq(feePolicy.quoteAllocatedInFee(100e18), 6e18 + 1e18);

        vm.stopPrank();
    }

    function test_quoteAllocatedInFee_when_using_both() public {
        // given
        position.setAsset(address(Addresses.vaUSDC));
        position.setBorrowToken(address(Addresses.msUSD));

        vm.startPrank(address(position));

        // w/ loss
        position.setTotalAllocated(position.latestTvl() - 50e18 + 100e18); // 50 loss + 100 amount in
        assertEq(feePolicy.quoteAllocatedInFee(100e18), 1e18);

        // w/ profit
        position.setTotalAllocated(position.latestTvl() + 100e18 + 100e18); // 100 profit + 100 amount in
        assertEq(feePolicy.quoteAllocatedInFee(100e18), 2e18 + 1e18);

        vm.stopPrank();
    }

    function test_quoteAllocatedOutFee_when_using_none() public {
        // given
        position.setAsset(address(Addresses.WETH));
        position.setBorrowToken(address(Addresses.DAI));

        vm.startPrank(address(position));

        // w/ loss
        position.setTotalAllocated(position.latestTvl() - 50e18 - 100e18); // 50 loss + 100 amount in
        assertEq(feePolicy.quoteAllocatedOutFee(100e18), 2e18);

        // w/ profit
        position.setTotalAllocated(position.latestTvl() + 100e18 - 50e18); // 100 profit + 50 amount out
        assertEq(feePolicy.quoteAllocatedOutFee(50e18), 10e18 + 1e18);

        vm.stopPrank();
    }

    function test_quoteAllocatedOutFee_when_using_only_vesper() public {
        // given
        position.setAsset(address(Addresses.vaUSDC));
        position.setBorrowToken(address(Addresses.DAI));

        vm.startPrank(address(position));

        // w/ loss
        position.setTotalAllocated(position.latestTvl() - 50e18 - 100e18); // 50 loss + 100 amount in
        assertEq(feePolicy.quoteAllocatedOutFee(100e18), 2e18);

        // w/ profit
        position.setTotalAllocated(position.latestTvl() + 100e18 - 50e18); // 100 profit + 50 amount out
        assertEq(feePolicy.quoteAllocatedOutFee(50e18), 4e18 + 1e18);

        vm.stopPrank();
    }

    function test_quoteAllocatedOutFee_when_using_only_metronome() public {
        // given
        position.setAsset(address(Addresses.WETH));
        position.setBorrowToken(address(Addresses.msUSD));

        vm.startPrank(address(position));

        // w/ loss
        position.setTotalAllocated(position.latestTvl() - 50e18 - 100e18); // 50 loss + 100 amount in
        assertEq(feePolicy.quoteAllocatedOutFee(100e18), 2e18);

        // w/ profit
        position.setTotalAllocated(position.latestTvl() + 100e18 - 50e18); // 100 profit + 50 amount out
        assertEq(feePolicy.quoteAllocatedOutFee(50e18), 6e18 + 1e18);

        vm.stopPrank();
    }

    function test_quoteAllocatedOutFee_when_using_both() public {
        // given
        position.setAsset(address(Addresses.vaUSDC));
        position.setBorrowToken(address(Addresses.msUSD));

        vm.startPrank(address(position));

        // w/ loss
        position.setTotalAllocated(position.latestTvl() - 50e18 - 100e18); // 50 loss + 100 amount in
        assertEq(feePolicy.quoteAllocatedOutFee(100e18), 2e18);

        // w/ profit
        position.setTotalAllocated(position.latestTvl() + 100e18 - 50e18); // 100 profit + 50 amount out
        assertEq(feePolicy.quoteAllocatedOutFee(50e18), 2e18 + 1e18);

        vm.stopPrank();
    }

    function test_quoteTimeBasedFee_when_using_none() public {
        // given
        position.setAsset(address(Addresses.WETH));
        position.setBorrowToken(address(Addresses.DAI));

        vm.startPrank(address(position));

        // w/ loss
        position.setTotalAllocated(position.latestTvl() - 100e18); // 100 loss
        assertEq(feePolicy.quoteTimeBasedFee(), 0);

        // w/ profit
        position.setTotalAllocated(position.latestTvl() + 100e18); // 100 profit
        assertEq(feePolicy.quoteTimeBasedFee(), 10e18);

        vm.stopPrank();
    }

    function test_quoteTimeBasedFee_when_using_only_vesper() public {
        // given
        position.setAsset(address(Addresses.vaUSDC));
        position.setBorrowToken(address(Addresses.DAI));

        vm.startPrank(address(position));

        // w/ loss
        position.setTotalAllocated(position.latestTvl() - 100e18); // 100 loss
        assertEq(feePolicy.quoteTimeBasedFee(), 0);

        // w/ profit
        position.setTotalAllocated(position.latestTvl() + 100e18); // 100 profit
        assertEq(feePolicy.quoteTimeBasedFee(), 4e18);

        vm.stopPrank();
    }

    function test_quoteTimeBasedFee_when_using_only_metronome() public {
        // given
        position.setAsset(address(Addresses.WETH));
        position.setBorrowToken(address(Addresses.msUSD));

        vm.startPrank(address(position));

        // w/ loss
        position.setTotalAllocated(position.latestTvl() - 100e18); // 100 loss
        assertEq(feePolicy.quoteTimeBasedFee(), 0);

        // w/ profit
        position.setTotalAllocated(position.latestTvl() + 100e18); // 100 profit
        assertEq(feePolicy.quoteTimeBasedFee(), 6e18);

        vm.stopPrank();
    }

    function test_quoteTimeBasedFee_when_using_both() public {
        // given
        position.setAsset(address(Addresses.vaUSDC));
        position.setBorrowToken(address(Addresses.msUSD));

        vm.startPrank(address(position));

        // w/ loss
        position.setTotalAllocated(position.latestTvl() - 100e18); // 100 loss
        assertEq(feePolicy.quoteTimeBasedFee(), 0);

        // w/ profit
        position.setTotalAllocated(position.latestTvl() + 100e18); // 100 profit
        assertEq(feePolicy.quoteTimeBasedFee(), 2e18);

        vm.stopPrank();
    }
}

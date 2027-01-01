// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {ChainlinkPriceOracle, IAggregatorV3} from "../src/oracles/ChainlinkPriceOracle.sol";

contract MockAggregator is IAggregatorV3 {
    uint8 public immutable override decimals;
    uint80 public roundId = 1;
    int256 public answer = 2_000e8;
    uint256 public startedAt;
    uint256 public updatedAt;
    uint80 public answeredInRound = 1;

    constructor(uint8 decimals_) {
        decimals = decimals_;
        startedAt = block.timestamp;
        updatedAt = block.timestamp;
    }

    function setRound(int256 answer_, uint256 startedAt_, uint256 updatedAt_, uint80 round_, uint80 answered_)
        external
    {
        answer = answer_;
        startedAt = startedAt_;
        updatedAt = updatedAt_;
        roundId = round_;
        answeredInRound = answered_;
    }

    function latestRoundData()
        external
        view
        override
        returns (uint80, int256, uint256, uint256, uint80)
    {
        return (roundId, answer, startedAt, updatedAt, answeredInRound);
    }
}

contract ChainlinkPriceOracleTest is Test {
    MockAggregator internal feed;
    MockAggregator internal sequencer;
    ChainlinkPriceOracle internal oracle;

    function setUp() public {
        feed = new MockAggregator(8);
        oracle = new ChainlinkPriceOracle(feed, 1 hours, IAggregatorV3(address(0)), 0);
    }

    function test_NormalizesEightDecimalAnswer() public view {
        assertEq(oracle.getPrice(), 2_000e18);
    }

    function test_RejectsStalePrice() public {
        vm.warp(2 days);
        feed.setRound(2_000e8, block.timestamp - 1 hours - 1, block.timestamp - 1 hours - 1, 2, 2);
        vm.expectRevert(ChainlinkPriceOracle.StalePrice.selector);
        oracle.getPrice();
    }

    function test_RejectsNegativePrice() public {
        feed.setRound(-1, block.timestamp, block.timestamp, 2, 2);
        vm.expectRevert(ChainlinkPriceOracle.NonPositiveAnswer.selector);
        oracle.getPrice();
    }

    function test_RejectsIncompleteRound() public {
        feed.setRound(2_000e8, block.timestamp, block.timestamp, 4, 3);
        vm.expectRevert(ChainlinkPriceOracle.InvalidRound.selector);
        oracle.getPrice();
    }

    function test_RejectsFutureTimestamp() public {
        feed.setRound(2_000e8, block.timestamp, block.timestamp + 1, 2, 2);
        vm.expectRevert(ChainlinkPriceOracle.FutureTimestamp.selector);
        oracle.getPrice();
    }

    function test_RejectsFutureStartedAt() public {
        feed.setRound(2_000e8, block.timestamp + 1, block.timestamp, 2, 2);
        vm.expectRevert(ChainlinkPriceOracle.InvalidRound.selector);
        oracle.getPrice();
    }

    function test_RejectsSequencerDown() public {
        sequencer = new MockAggregator(0);
        sequencer.setRound(1, 1, block.timestamp, 2, 2);
        ChainlinkPriceOracle guarded =
            new ChainlinkPriceOracle(feed, 1 hours, sequencer, 1 hours);
        vm.expectRevert(ChainlinkPriceOracle.SequencerDown.selector);
        guarded.getPrice();
    }

    function test_RejectsDuringSequencerGracePeriod() public {
        vm.warp(2 days);
        sequencer = new MockAggregator(0);
        sequencer.setRound(0, block.timestamp - 30 minutes, block.timestamp, 2, 2);
        ChainlinkPriceOracle guarded =
            new ChainlinkPriceOracle(feed, 1 hours, sequencer, 1 hours);
        vm.expectRevert(ChainlinkPriceOracle.SequencerGracePeriod.selector);
        guarded.getPrice();
    }

    function test_RejectsIncompleteSequencerRound() public {
        vm.warp(2 days);
        sequencer = new MockAggregator(0);
        sequencer.setRound(0, block.timestamp - 2 hours, block.timestamp, 2, 1);
        ChainlinkPriceOracle guarded =
            new ChainlinkPriceOracle(feed, 1 hours, sequencer, 1 hours);
        vm.expectRevert(ChainlinkPriceOracle.InvalidRound.selector);
        guarded.getPrice();
    }

    function test_RejectsFutureSequencerTimestamp() public {
        vm.warp(2 days);
        sequencer = new MockAggregator(0);
        sequencer.setRound(0, block.timestamp - 2 hours, block.timestamp + 1, 2, 2);
        ChainlinkPriceOracle guarded =
            new ChainlinkPriceOracle(feed, 1 hours, sequencer, 1 hours);
        vm.expectRevert(ChainlinkPriceOracle.InvalidRound.selector);
        guarded.getPrice();
    }

    function test_AllowsPriceAfterSequencerGracePeriod() public {
        vm.warp(2 days);
        feed.setRound(2_000e8, block.timestamp, block.timestamp, 2, 2);
        sequencer = new MockAggregator(0);
        sequencer.setRound(0, block.timestamp - 2 hours, block.timestamp, 2, 2);
        ChainlinkPriceOracle guarded =
            new ChainlinkPriceOracle(feed, 1 hours, sequencer, 1 hours);
        assertEq(guarded.getPrice(), 2_000e18);
    }
}

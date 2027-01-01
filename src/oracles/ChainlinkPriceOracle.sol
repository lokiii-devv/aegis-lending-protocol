// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IPriceOracle} from "../interfaces/IPriceOracle.sol";

interface IAggregatorV3 {
    function decimals() external view returns (uint8);
    function latestRoundData()
        external
        view
        returns (uint80 roundId, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound);
}

/// @notice Read-only Chainlink-compatible oracle adapter. Configure the correct feed per market/chain.
contract ChainlinkPriceOracle is IPriceOracle {
    error InvalidConfiguration();
    error InvalidRound();
    error NonPositiveAnswer();
    error StalePrice();
    error FutureTimestamp();
    error UnsupportedDecimals();
    error PriceOverflow();
    error SequencerDown();
    error SequencerGracePeriod();

    IAggregatorV3 public immutable priceFeed;
    IAggregatorV3 public immutable sequencerUptimeFeed;
    uint32 public immutable maxAge;
    uint32 public immutable sequencerGracePeriod;
    uint8 public immutable feedDecimals;

    constructor(
        IAggregatorV3 priceFeed_,
        uint32 maxAge_,
        IAggregatorV3 sequencerUptimeFeed_,
        uint32 sequencerGracePeriod_
    ) {
        if (address(priceFeed_) == address(0) || maxAge_ == 0) revert InvalidConfiguration();
        if (
            (address(sequencerUptimeFeed_) == address(0) && sequencerGracePeriod_ != 0)
                || (address(sequencerUptimeFeed_) != address(0) && sequencerGracePeriod_ == 0)
        ) revert InvalidConfiguration();

        uint8 decimals_ = priceFeed_.decimals();
        if (decimals_ > 18) revert UnsupportedDecimals();

        priceFeed = priceFeed_;
        maxAge = maxAge_;
        sequencerUptimeFeed = sequencerUptimeFeed_;
        sequencerGracePeriod = sequencerGracePeriod_;
        feedDecimals = decimals_;
    }

    /// @notice Returns the debt-token-per-ETH price normalized to 18 decimals.
    function getPrice() external view returns (uint256) {
        _checkSequencer();

        (uint80 roundId, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound) =
            priceFeed.latestRoundData();

        if (
            roundId == 0 || answeredInRound < roundId || startedAt == 0 || updatedAt == 0
                || startedAt > block.timestamp
        ) revert InvalidRound();
        if (answer <= 0) revert NonPositiveAnswer();
        if (updatedAt > block.timestamp) revert FutureTimestamp();
        if (block.timestamp - updatedAt > maxAge) revert StalePrice();

        uint256 multiplier = 10 ** (18 - feedDecimals);
        uint256 unsignedAnswer = uint256(answer);
        if (unsignedAnswer > type(uint256).max / multiplier) revert PriceOverflow();
        return unsignedAnswer * multiplier;
    }

    function _checkSequencer() internal view {
        if (address(sequencerUptimeFeed) == address(0)) return;

        (
            uint80 roundId,
            int256 status,
            uint256 startedAt,
            uint256 updatedAt,
            uint80 answeredInRound
        ) = sequencerUptimeFeed.latestRoundData();
        if (
            roundId == 0 || answeredInRound < roundId || updatedAt == 0
                || updatedAt > block.timestamp
        ) revert InvalidRound();
        if (status != 0) revert SequencerDown();
        if (
            startedAt == 0 || startedAt > block.timestamp
                || block.timestamp - startedAt <= sequencerGracePeriod
        ) revert SequencerGracePeriod();
    }
}

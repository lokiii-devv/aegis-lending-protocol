// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IPriceOracle} from "../interfaces/IPriceOracle.sol";

/// @notice Mutable testnet-only oracle. Never use as a production price source.
contract TestnetPriceOracle is IPriceOracle {
    address public immutable owner;
    uint256 public price;

    error NotOwner();
    error InvalidPrice();

    event PriceUpdated(uint256 oldPrice, uint256 newPrice);

    constructor(address owner_, uint256 initialPrice) {
        if (owner_ == address(0) || initialPrice == 0) revert InvalidPrice();
        owner = owner_;
        price = initialPrice;
    }

    function setPrice(uint256 newPrice) external {
        if (msg.sender != owner) revert NotOwner();
        if (newPrice == 0) revert InvalidPrice();
        uint256 oldPrice = price;
        price = newPrice;
        emit PriceUpdated(oldPrice, newPrice);
    }

    function getPrice() external view returns (uint256) {
        return price;
    }
}

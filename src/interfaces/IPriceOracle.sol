// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

interface IPriceOracle {
    /// @notice Returns debt-token units (18 decimals) for one ETH (18 decimals), scaled to 1e18.
    /// @dev Implementations must enforce their own freshness and validity policy.
    function getPrice() external view returns (uint256 price18);
}

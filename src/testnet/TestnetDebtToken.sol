// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @notice Faucet-style test asset for Base Sepolia demonstrations only.
contract TestnetDebtToken is ERC20 {
    constructor() ERC20("Aegis Test USD", "aUSD") {
        _mint(msg.sender, 5_000_000e18);
    }
}

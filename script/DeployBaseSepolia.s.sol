// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Script} from "forge-std/Script.sol";
import {console2} from "forge-std/console2.sol";
import {AegisMarket} from "../src/AegisMarket.sol";
import {TestnetDebtToken} from "../src/testnet/TestnetDebtToken.sol";
import {TestnetPriceOracle} from "../src/testnet/TestnetPriceOracle.sol";

/// @notice Deploys a complete DEMO environment to Base Sepolia.
/// @dev The included mock oracle is owner-updatable and is not suitable for production.
contract DeployAegisBaseSepolia is Script {
    error UnsupportedChain(uint256 actualChainId);

    function run()
        external
        returns (TestnetDebtToken token, TestnetPriceOracle oracle, AegisMarket market)
    {
        if (block.chainid != 84532) revert UnsupportedChain(block.chainid);

        uint256 deployerKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerKey);

        vm.startBroadcast(deployerKey);
        token = new TestnetDebtToken();
        oracle = new TestnetPriceOracle(deployer, 2_000e18);
        market = new AegisMarket(token, oracle, 7_500, 8_000, 500, 5_000);
        token.transfer(address(market), 1_000_000e18);
        vm.stopBroadcast();

        console2.log("TestnetDebtToken", address(token));
        console2.log("TestnetPriceOracle", address(oracle));
        console2.log("AegisMarket", address(market));
        console2.log("Deployer / oracle owner", deployer);
    }
}

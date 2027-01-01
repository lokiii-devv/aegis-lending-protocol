// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import { Script } from "forge-std/Script.sol";
import { AegisMarket } from "../src/AegisMarket.sol";
import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import { IPriceOracle } from "../src/interfaces/IPriceOracle.sol";

/// @notice Deploys one configured ETH-collateral / ERC20-debt market.
contract DeployAegis is Script {
    function run() external returns (AegisMarket market) {
        uint256 deployerKey = vm.envUint("PRIVATE_KEY");
        IERC20 debtToken = IERC20(vm.envAddress("DEBT_TOKEN"));
        IPriceOracle oracle = IPriceOracle(vm.envAddress("PRICE_ORACLE"));

        uint16 ltv = uint16(vm.envUint("LTV_BPS"));
        uint16 liquidationThreshold = uint16(vm.envUint("LIQUIDATION_THRESHOLD_BPS"));
        uint16 liquidationBonus = uint16(vm.envUint("LIQUIDATION_BONUS_BPS"));
        uint16 closeFactor = uint16(vm.envUint("CLOSE_FACTOR_BPS"));

        vm.startBroadcast(deployerKey);
        market = new AegisMarket(
            debtToken, oracle, ltv, liquidationThreshold, liquidationBonus, closeFactor
        );
        vm.stopBroadcast();
    }
}

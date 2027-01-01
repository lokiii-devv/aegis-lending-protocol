// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {AegisMarket} from "../src/AegisMarket.sol";
import {IPriceOracle} from "../src/interfaces/IPriceOracle.sol";

contract ToggleFeeDebt is IERC20Metadata {
    string public constant override name = "Fee Test Debt";
    string public constant override symbol = "fDEBT";
    uint8 public constant override decimals = 18;
    uint256 public override totalSupply;
    mapping(address => uint256) public override balanceOf;
    mapping(address => mapping(address => uint256)) public override allowance;
    bool public feeEnabled;

    function mint(address to, uint256 amount) external {
        balanceOf[to] += amount;
        totalSupply += amount;
    }

    function setFeeEnabled(bool enabled) external {
        feeEnabled = enabled;
    }

    function transfer(address to, uint256 amount) external override returns (bool) {
        _transfer(msg.sender, to, amount);
        return true;
    }

    function approve(address spender, uint256 amount) external override returns (bool) {
        allowance[msg.sender][spender] = amount;
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external override returns (bool) {
        uint256 allowed = allowance[from][msg.sender];
        if (allowed != type(uint256).max) allowance[from][msg.sender] = allowed - amount;
        _transfer(from, to, amount);
        return true;
    }

    function _transfer(address from, address to, uint256 amount) internal {
        require(to != address(0), "zero recipient");
        balanceOf[from] -= amount;
        uint256 fee = feeEnabled ? amount / 100 : 0;
        balanceOf[to] += amount - fee;
        if (fee != 0) totalSupply -= fee;
    }
}

contract AegisTokenBehaviorOracle is IPriceOracle {
    uint256 public price = 2_000e18;

    function setPrice(uint256 nextPrice) external {
        price = nextPrice;
    }

    function getPrice() external view returns (uint256) {
        return price;
    }
}

contract AegisMarketTokenBehaviorTest is Test {
    address internal constant BORROWER = address(0xA11CE);
    address internal constant LIQUIDATOR = address(0xB0B);
    ToggleFeeDebt internal token;
    AegisTokenBehaviorOracle internal oracle;
    AegisMarket internal market;

    function setUp() public {
        token = new ToggleFeeDebt();
        oracle = new AegisTokenBehaviorOracle();
        market = new AegisMarket(token, oracle, 7_500, 8_000, 500, 5_000);
        token.mint(address(market), 10_000e18);
        vm.deal(BORROWER, 2 ether);
        vm.deal(LIQUIDATOR, 1 ether);
    }

    function _openPosition() internal {
        vm.startPrank(BORROWER);
        market.supplyCollateral{value: 1 ether}();
        market.borrow(100e18);
        vm.stopPrank();
    }

    function test_BorrowRejectsFeeOnTransferDebtToken() public {
        vm.prank(BORROWER);
        market.supplyCollateral{value: 1 ether}();
        token.setFeeEnabled(true);

        vm.prank(BORROWER);
        vm.expectRevert(AegisMarket.UnsupportedTokenBehavior.selector);
        market.borrow(100e18);

        assertEq(market.debt(BORROWER), 0);
        assertEq(token.balanceOf(BORROWER), 0);
        assertEq(token.balanceOf(address(market)), 10_000e18);
    }

    function test_RepayRejectsFeeOnTransferDebtToken() public {
        _openPosition();
        token.mint(BORROWER, 100e18);
        vm.prank(BORROWER);
        token.approve(address(market), type(uint256).max);
        token.setFeeEnabled(true);

        vm.prank(BORROWER);
        vm.expectRevert(AegisMarket.UnsupportedTokenBehavior.selector);
        market.repay(100e18);

        assertEq(market.debt(BORROWER), 100e18);
        assertEq(token.balanceOf(BORROWER), 200e18);
        assertEq(token.balanceOf(address(market)), 10_000e18 - 100e18);
    }

    function test_LiquidationRejectsFeeOnTransferDebtToken() public {
        _openPosition();
        oracle.setPrice(100e18);
        token.mint(LIQUIDATOR, 50e18);
        vm.prank(LIQUIDATOR);
        token.approve(address(market), type(uint256).max);
        token.setFeeEnabled(true);

        vm.prank(LIQUIDATOR);
        vm.expectRevert(AegisMarket.UnsupportedTokenBehavior.selector);
        market.liquidate(BORROWER, 50e18);

        assertEq(market.debt(BORROWER), 100e18);
        assertEq(market.collateral(BORROWER), 1 ether);
        assertEq(token.balanceOf(LIQUIDATOR), 50e18);
    }
}

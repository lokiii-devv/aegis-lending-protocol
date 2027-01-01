// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";
import {AegisMarket} from "../src/AegisMarket.sol";
import {IPriceOracle} from "../src/interfaces/IPriceOracle.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";

contract MockDebt is IERC20Metadata {
    string public constant override name = "Mock USD";
    string public constant override symbol = "mUSD";
    uint8 public constant override decimals = 18;
    uint256 public override totalSupply;
    bool public feeOnTransfer;
    mapping(address => uint256) public override balanceOf;
    mapping(address => mapping(address => uint256)) public override allowance;

    function mint(address to, uint256 amount) external {
        balanceOf[to] += amount;
        totalSupply += amount;
    }

    function setFeeOnTransfer(bool enabled) external {
        feeOnTransfer = enabled;
    }

    function transfer(address to, uint256 amount) external override returns (bool) {
        balanceOf[msg.sender] -= amount;
        uint256 received = feeOnTransfer ? amount - 1 : amount;
        balanceOf[to] += received;
        totalSupply -= amount - received;
        return true;
    }

    function approve(address spender, uint256 amount) external override returns (bool) {
        allowance[msg.sender][spender] = amount;
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external override returns (bool) {
        uint256 allowed = allowance[from][msg.sender];
        if (allowed != type(uint256).max) allowance[from][msg.sender] = allowed - amount;
        balanceOf[from] -= amount;
        uint256 received = feeOnTransfer ? amount - 1 : amount;
        balanceOf[to] += received;
        totalSupply -= amount - received;
        return true;
    }
}

contract MockPriceOracle is IPriceOracle {
    uint256 public price = 2_000e18;
    bool public shouldRevert;

    function setPrice(uint256 price_) external { price = price_; }
    function setShouldRevert(bool value) external { shouldRevert = value; }
    function getPrice() external view returns (uint256) {
        require(!shouldRevert, "oracle unavailable");
        return price;
    }
}

contract RejectingEthReceiver {
    AegisMarket public immutable market;

    constructor(AegisMarket market_) {
        market = market_;
    }

    function supply() external payable {
        market.supplyCollateral{value: msg.value}();
    }

    function withdraw(uint256 amount) external {
        market.withdrawCollateral(amount);
    }

    receive() external payable {
        revert("receiver rejects ETH");
    }
}

contract ReenteringEthReceiver {
    AegisMarket public immutable market;
    bool public reentryAttempted;
    bool public reentrySucceeded;

    constructor(AegisMarket market_) {
        market = market_;
    }

    function supply() external payable {
        market.supplyCollateral{value: msg.value}();
    }

    function withdraw(uint256 amount) external {
        market.withdrawCollateral(amount);
    }

    receive() external payable {
        reentryAttempted = true;
        try market.withdrawCollateral(msg.value) {
            reentrySucceeded = true;
        } catch {}
    }
}

contract AegisMarketTest is Test {
    MockDebt internal token;
    MockPriceOracle internal oracle;
    AegisMarket internal market;
    address internal borrower = address(0xB0B);
    address internal liquidator = address(0x11A);

    function setUp() public {
        token = new MockDebt();
        oracle = new MockPriceOracle();
        market = new AegisMarket(token, oracle, 7_500, 8_000, 500, 5_000);
        token.mint(address(market), 1_000_000e18);
        token.mint(liquidator, 10_000e18);
        vm.deal(borrower, 10 ether);
        vm.deal(liquidator, 10 ether);
        vm.prank(liquidator);
        token.approve(address(market), type(uint256).max);
    }

    function _openPosition(uint256 debtAmount) internal {
        vm.startPrank(borrower);
        market.supplyCollateral{value: 1 ether}();
        market.borrow(debtAmount);
        vm.stopPrank();
    }

    function test_BorrowAtLtvLimit() public {
        _openPosition(1_500e18);
        assertEq(market.debt(borrower), 1_500e18);
        assertTrue(market.isHealthy(borrower));
    }

    function test_RevertBorrowAboveLtv() public {
        vm.startPrank(borrower);
        market.supplyCollateral{value: 1 ether}();
        vm.expectRevert(AegisMarket.InsufficientCollateral.selector);
        market.borrow(1_500e18 + 1);
        vm.stopPrank();
    }

    function test_RepayReducesDebt() public {
        _openPosition(1_000e18);
        vm.startPrank(borrower);
        token.approve(address(market), type(uint256).max);
        uint256 repaid = market.repay(400e18);
        vm.stopPrank();
        assertEq(repaid, 400e18);
        assertEq(market.debt(borrower), 600e18);
    }

    function test_WithdrawCannotMakePositionUnhealthy() public {
        _openPosition(1_000e18);
        vm.prank(borrower);
        vm.expectRevert(AegisMarket.UnhealthyPosition.selector);
        market.withdrawCollateral(0.5 ether);
    }

    function test_DebtFreeWithdrawalSucceedsWhenOracleUnavailable() public {
        vm.prank(borrower);
        market.supplyCollateral{value: 1 ether}();
        oracle.setShouldRevert(true);

        uint256 balanceBefore = borrower.balance;
        vm.prank(borrower);
        market.withdrawCollateral(0.4 ether);

        assertEq(borrower.balance, balanceBefore + 0.4 ether);
        assertEq(market.collateral(borrower), 0.6 ether);
    }

    function test_DebtPositionWithdrawalStillRequiresOracle() public {
        _openPosition(1_000e18);
        oracle.setShouldRevert(true);

        vm.prank(borrower);
        vm.expectRevert(bytes("oracle unavailable"));
        market.withdrawCollateral(0.01 ether);
    }

    function test_FeeOnTransferDebtTokenBorrowRevertsAndRollsBack() public {
        token.setFeeOnTransfer(true);
        vm.prank(borrower);
        market.supplyCollateral{value: 1 ether}();

        uint256 marketBalanceBefore = token.balanceOf(address(market));
        uint256 borrowerBalanceBefore = token.balanceOf(borrower);
        vm.prank(borrower);
        vm.expectRevert(AegisMarket.UnsupportedTokenBehavior.selector);
        market.borrow(100e18);

        assertEq(market.debt(borrower), 0);
        assertEq(token.balanceOf(address(market)), marketBalanceBefore);
        assertEq(token.balanceOf(borrower), borrowerBalanceBefore);
    }

    function test_RejectingETHReceiverCannotLoseCollateralAccounting() public {
        RejectingEthReceiver receiver = new RejectingEthReceiver(market);
        vm.deal(address(receiver), 1 ether);
        receiver.supply{value: 1 ether}();

        vm.expectRevert(AegisMarket.NativeTransferFailed.selector);
        receiver.withdraw(0.4 ether);

        assertEq(market.collateral(address(receiver)), 1 ether);
    }

    function test_ReentrantETHReceiverCannotWithdrawTwice() public {
        ReenteringEthReceiver receiver = new ReenteringEthReceiver(market);
        vm.deal(address(receiver), 1 ether);
        receiver.supply{value: 1 ether}();

        receiver.withdraw(0.4 ether);

        assertTrue(receiver.reentryAttempted());
        assertFalse(receiver.reentrySucceeded());
        assertEq(market.collateral(address(receiver)), 0.6 ether);
        assertEq(address(receiver).balance, 0.4 ether);
    }

    function test_FeeOnTransferRepaymentRevertsAndRollsBackDebt() public {
        _openPosition(100e18);
        vm.prank(borrower);
        token.approve(address(market), type(uint256).max);
        token.setFeeOnTransfer(true);

        uint256 marketBalanceBefore = token.balanceOf(address(market));
        uint256 borrowerBalanceBefore = token.balanceOf(borrower);
        vm.prank(borrower);
        vm.expectRevert(AegisMarket.UnsupportedTokenBehavior.selector);
        market.repay(50e18);

        assertEq(market.debt(borrower), 100e18);
        assertEq(token.balanceOf(address(market)), marketBalanceBefore);
        assertEq(token.balanceOf(borrower), borrowerBalanceBefore);
    }

    function test_LiquidationRespectsCloseFactorAndBonus() public {
        _openPosition(1_500e18);
        oracle.setPrice(1_000e18);
        vm.prank(liquidator);
        (uint256 repaid, uint256 seized) = market.liquidate(borrower, 1_500e18);
        assertEq(repaid, 750e18);
        assertEq(seized, 0.7875 ether);
        assertEq(market.debt(borrower), 750e18);
        assertEq(market.collateral(borrower), 0.2125 ether);
    }

    function test_LiquidationRoundingNeverSeizesMoreThanCollateral() public {
        AegisMarket fullCloseMarket = new AegisMarket(token, oracle, 7_500, 8_000, 500, 10_000);
        token.mint(address(fullCloseMarket), 1_000_000e18);
        vm.prank(borrower);
        fullCloseMarket.supplyCollateral{value: 1 ether}();
        vm.prank(borrower);
        fullCloseMarket.borrow(1_500e18);
        oracle.setPrice(1_000e18);
        vm.prank(liquidator);
        token.approve(address(fullCloseMarket), type(uint256).max);
        vm.prank(liquidator);
        (, uint256 seized) = fullCloseMarket.liquidate(borrower, 1_500e18);
        assertLe(seized, 1 ether);
        assertEq(seized, 0.999999999999999999 ether);
        assertEq(fullCloseMarket.collateral(borrower), 1);
    }

    function testFuzz_BorrowWithinLtv(uint96 collateralAmount) public {
        uint256 amount = bound(uint256(collateralAmount), 0.01 ether, 10 ether);
        uint256 maxDebt = (amount * 2_000e18 / 1e18) * 7_500 / 10_000;
        vm.startPrank(borrower);
        market.supplyCollateral{value: amount}();
        market.borrow(maxDebt);
        vm.stopPrank();
        assertLe(market.debt(borrower), maxDebt);
    }
}

contract AegisHandler is Test {
    MockDebt internal immutable token;
    MockPriceOracle internal immutable oracle;
    AegisMarket internal immutable market;
    address internal constant USER = address(0xA11CE);

    constructor(MockDebt token_, MockPriceOracle oracle_, AegisMarket market_) {
        token = token_;
        oracle = oracle_;
        market = market_;
    }

    function supply(uint96 rawAmount) external {
        uint256 amount = bound(uint256(rawAmount), 1e12, 10 ether);
        vm.deal(USER, amount);
        vm.prank(USER);
        market.supplyCollateral{value: amount}();
    }

    function borrow(uint96 rawAmount) external {
        uint256 collateralValue = market.collateral(USER) * oracle.price() / 1e18;
        uint256 limit = collateralValue * market.loanToValueBps() / 10_000;
        uint256 currentDebt = market.debt(USER);
        if (limit <= currentDebt) return;
        uint256 amount = bound(uint256(rawAmount), 1, limit - currentDebt);
        vm.prank(USER);
        try market.borrow(amount) {} catch {}
    }

    function repay(uint96 rawAmount) external {
        uint256 outstanding = market.debt(USER);
        if (outstanding == 0) return;
        uint256 amount = bound(uint256(rawAmount), 1, outstanding);
        vm.startPrank(USER);
        token.mint(USER, amount);
        token.approve(address(market), amount);
        market.repay(amount);
        vm.stopPrank();
    }

    function withdraw(uint96 rawAmount) external {
        uint256 current = market.collateral(USER);
        if (current == 0) return;
        uint256 amount = bound(uint256(rawAmount), 1, current);
        vm.prank(USER);
        try market.withdrawCollateral(amount) {} catch {}
    }
}

contract AegisInvariantTest is StdInvariant, Test {
    MockDebt internal token;
    MockPriceOracle internal oracle;
    AegisMarket internal market;
    AegisHandler internal handler;
    address internal constant USER = address(0xA11CE);

    function setUp() public {
        token = new MockDebt();
        oracle = new MockPriceOracle();
        market = new AegisMarket(token, oracle, 7_500, 8_000, 500, 5_000);
        token.mint(address(market), 10_000_000e18);
        handler = new AegisHandler(token, oracle, market);
        targetContract(address(handler));
    }

    function invariant_DebtNeverExceedsLiquidationThresholdValue() public view {
        uint256 value = market.collateral(USER) * oracle.price() / 1e18;
        uint256 maxDebt = value * market.liquidationThresholdBps() / 10_000;
        assertLe(market.debt(USER), maxDebt);
    }
}

// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {AegisMarketV2} from "../src/AegisMarketV2.sol";
import {IPriceOracle} from "../src/interfaces/IPriceOracle.sol";

contract V2MockDebt is IERC20Metadata {
    string public constant override name = "V2 Mock USD";
    string public constant override symbol = "v2USD";
    uint8 public constant override decimals = 18;
    uint256 public override totalSupply;
    bool public feeOnTransfer;
    address public callbackTarget;
    bytes public callbackData;
    bytes public callbackResult;
    bool public callbackAttempted;
    bool public callbackSucceeded;
    mapping(address => uint256) public override balanceOf;
    mapping(address => mapping(address => uint256)) public override allowance;

    function mint(address to, uint256 amount) external {
        balanceOf[to] += amount;
        totalSupply += amount;
    }

    function setFeeOnTransfer(bool enabled) external {
        feeOnTransfer = enabled;
    }

    function configureCallback(address target, bytes calldata data) external {
        callbackTarget = target;
        callbackData = data;
        callbackAttempted = false;
        callbackSucceeded = false;
        delete callbackResult;
    }

    function _attemptCallback() internal {
        if (callbackTarget == address(0)) return;
        callbackAttempted = true;
        (callbackSucceeded, callbackResult) = callbackTarget.call(callbackData);
    }

    function transfer(address to, uint256 amount) external override returns (bool) {
        balanceOf[msg.sender] -= amount;
        uint256 received = feeOnTransfer ? amount - 1 : amount;
        balanceOf[to] += received;
        totalSupply -= amount - received;
        _attemptCallback();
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
        _attemptCallback();
        return true;
    }
}

contract V2MockOracle is IPriceOracle {
    uint256 public price = 2_000e18;

    function setPrice(uint256 newPrice) external {
        price = newPrice;
    }

    function getPrice() external view returns (uint256) {
        return price;
    }
}


contract V2RejectingEthReceiver {
    AegisMarketV2 public immutable market;

    constructor(AegisMarketV2 market_) {
        market = market_;
    }

    function supply() external payable {
        market.supplyCollateral{value: msg.value}();
    }

    function withdraw(uint256 amount) external {
        market.withdrawCollateral(amount);
    }

    receive() external payable {
        revert("reject ETH");
    }
}

contract V2ReenteringEthReceiver {
    AegisMarketV2 public immutable market;
    bool public reentryAttempted;
    bool public reentrySucceeded;

    constructor(AegisMarketV2 market_) {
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

contract AegisMarketV2Test is Test {
    V2MockDebt internal token;
    V2MockOracle internal oracle;
    AegisMarketV2 internal market;

    address internal supplier = address(0x5150);
    address internal supplier2 = address(0x5151);
    address internal borrower = address(0xB0B);
    address internal liquidator = address(0x11A);
    address internal guardian = address(0x6A);

    function setUp() public {
        token = new V2MockDebt();
        oracle = new V2MockOracle();

        AegisMarketV2.RiskConfig memory risk = AegisMarketV2.RiskConfig({
            loanToValueBps: 7_500,
            liquidationThresholdBps: 8_000,
            liquidationBonusBps: 500,
            closeFactorBps: 5_000,
            reserveFactorBps: 1_000
        });
        AegisMarketV2.RateModel memory rates = AegisMarketV2.RateModel({
            baseRatePerSecond: 1e9,
            slope1PerSecond: 2e9,
            slope2PerSecond: 5e9,
            kinkBps: 8_000,
            maxRatePerSecond: 1e10
        });
        market = new AegisMarketV2(
            token,
            oracle,
            address(this),
            guardian,
            risk,
            rates
        );

        token.mint(supplier, 100_000e18);
        token.mint(supplier2, 100_000e18);
        token.mint(borrower, 10_000e18);
        token.mint(liquidator, 10_000e18);
        vm.deal(borrower, 20 ether);
        vm.deal(liquidator, 20 ether);

        vm.prank(supplier);
        token.approve(address(market), type(uint256).max);
        vm.prank(supplier2);
        token.approve(address(market), type(uint256).max);
        vm.prank(borrower);
        token.approve(address(market), type(uint256).max);
        vm.prank(liquidator);
        token.approve(address(market), type(uint256).max);
    }

    function _deposit(uint256 amount) internal {
        vm.prank(supplier);
        market.deposit(amount);
    }

    function _openPosition(uint256 amount) internal {
        vm.prank(borrower);
        market.supplyCollateral{value: 1 ether}();
        vm.prank(borrower);
        market.borrow(amount);
    }

    function test_DepositAndRedeemAtPar() public {
        _deposit(1_000e18);
        uint256 shares = market.supplierShares(supplier);
        assertEq(shares, 1_000e18);
        assertEq(market.totalAssets(), 1_000e18);

        vm.prank(supplier);
        uint256 assets = market.redeem(shares);

        assertEq(assets, 1_000e18);
        assertEq(market.supplierShares(supplier), 0);
        assertEq(token.balanceOf(address(market)), 0);
    }

    function test_BorrowWithinLtvAndRepay() public {
        _deposit(2_000e18);
        _openPosition(1_000e18);

        assertGe(market.debtOf(borrower), 1_000e18);
        assertTrue(market.isHealthy(borrower));
        assertEq(market.availableLiquidity(), 1_000e18);

        uint256 debt = market.debtOf(borrower);
        vm.prank(borrower);
        uint256 repaid = market.repay(debt);

        assertEq(repaid, debt);
        assertEq(market.debtOf(borrower), 0);
    }

    function test_BorrowAboveLtvReverts() public {
        _deposit(2_000e18);
        vm.prank(borrower);
        market.supplyCollateral{value: 1 ether}();

        vm.prank(borrower);
        vm.expectRevert(AegisMarketV2.InsufficientCollateral.selector);
        market.borrow(1_500e18 + 1);
    }

    function test_InterestAccruesAndAddsProtocolReserves() public {
        _deposit(2_000e18);
        _openPosition(1_000e18);
        uint256 debtBefore = market.totalDebt();
        uint256 navBefore = market.totalAssets();

        vm.warp(block.timestamp + 30 days);
        market.accrueInterest();

        assertGt(market.borrowIndex(), 1e18);
        assertGt(market.totalDebt(), debtBefore);
        assertGt(market.protocolReserves(), 0);
        assertGt(market.totalAssets(), navBefore);
        assertEq(market.lastAccrual(), block.timestamp);
    }

    function test_SecondSupplierMintsSharesAtAccruedExchangeRate() public {
        _deposit(2_000e18);
        _openPosition(1_000e18);
        vm.warp(block.timestamp + 30 days);
        market.accrueInterest();

        vm.prank(supplier2);
        uint256 shares = market.deposit(1_000e18);

        assertLt(shares, 1_000e18);
        assertEq(market.supplierShares(supplier2), shares);
    }

    function test_CollectedInterestIsProtectedAsReserveCash() public {
        _deposit(2_000e18);
        _openPosition(1_000e18);
        vm.warp(block.timestamp + 30 days);
        market.accrueInterest();

        uint256 debt = market.debtOf(borrower);
        vm.prank(borrower);
        uint256 repaid = market.repay(debt);

        assertEq(repaid, debt);
        assertGt(market.reserveCash(), 0);
        assertLe(market.reserveCash(), market.protocolReserves());
        assertEq(market.availableLiquidity(), token.balanceOf(address(market)) - market.reserveCash());
    }

    function test_RedeemCannotSpendReserveCash() public {
        _deposit(2_000e18);
        _openPosition(1_000e18);
        vm.warp(block.timestamp + 30 days);
        market.accrueInterest();
        uint256 borrowerDebt = market.debtOf(borrower);
        vm.prank(borrower);
        market.repay(borrowerDebt);

        uint256 cashBefore = token.balanceOf(address(market));
        uint256 reserveCash = market.reserveCash();
        uint256 shares = market.supplierShares(supplier);
        vm.prank(supplier);
        uint256 assets = market.redeem(shares);

        assertEq(assets, cashBefore - reserveCash);
        assertEq(token.balanceOf(address(market)), reserveCash);
    }

    function test_LiquidationRespectsCloseFactorAndBonus() public {
        _deposit(2_000e18);
        _openPosition(1_500e18);
        oracle.setPrice(1_000e18);

        vm.prank(liquidator);
        (uint256 repaid, uint256 seized) = market.liquidate(borrower, 1_500e18);

        assertEq(repaid, 750e18);
        assertEq(seized, 0.7875 ether);
        assertEq(market.collateral(borrower), 0.2125 ether);
        assertEq(market.debtOf(borrower), 750e18);
    }

    function test_LiquidatedPositionCanWriteOffBadDebtAgainstReservesFirst() public {
        _deposit(2_000e18);
        _openPosition(1_500e18);
        vm.warp(block.timestamp + 30 days);
        market.accrueInterest();
        assertGt(market.protocolReserves(), 0);

        oracle.setPrice(100e18);
        vm.prank(liquidator);
        (, uint256 seized) = market.liquidate(borrower, 1_000e18);
        assertEq(seized, 1 ether);
        assertEq(market.collateral(borrower), 0);
        assertGt(market.debtOf(borrower), 0);

        uint256 sharesBefore = market.totalDebtShares();
        assertGt(sharesBefore, 0);
        (uint256 badDebt, uint256 reservesUsed, uint256 supplierLoss) =
            market.writeOffBadDebt(borrower);

        assertGt(badDebt, 0);
        assertEq(market.borrowerDebtShares(borrower), 0);
        assertEq(market.totalDebtShares(), 0);
        assertGt(reservesUsed, 0);
        assertGt(supplierLoss, 0);
        assertEq(market.uncoveredBadDebt(), supplierLoss);
        assertEq(market.protocolReserves(), 0);
    }

    function test_WriteOffRequiresExhaustedCollateral() public {
        _deposit(2_000e18);
        _openPosition(500e18);

        vm.expectRevert(AegisMarketV2.NoBadDebtToWriteOff.selector);
        market.writeOffBadDebt(borrower);
    }

    function test_PauseBlocksRiskyActionsButNotRepaymentOrSupply() public {
        _deposit(2_000e18);
        _openPosition(500e18);

        vm.prank(guardian);
        market.pauseRiskyActions();

        vm.prank(borrower);
        vm.expectRevert(AegisMarketV2.Unauthorized.selector);
        market.borrow(1);

        vm.prank(supplier);
        vm.expectRevert(AegisMarketV2.Unauthorized.selector);
        market.redeem(1);

        vm.prank(borrower);
        market.repay(100e18);

        vm.prank(supplier2);
        market.deposit(100e18);
    }

    function test_GuardianCannotUnpause() public {
        vm.prank(guardian);
        market.pauseRiskyActions();

        vm.prank(guardian);
        vm.expectRevert(AegisMarketV2.Unauthorized.selector);
        market.setPauseState(false, false, false);

        market.setPauseState(false, false, false);
        assertFalse(market.borrowingPaused());
    }

    function test_GuardianCanBeRotatedByOwner() public {
        address newGuardian = address(0x6B);
        market.setGuardian(newGuardian);
        assertEq(market.guardian(), newGuardian);
    }

    function test_FeeOnTransferTokenRejectedOnDeposit() public {
        token.setFeeOnTransfer(true);
        vm.prank(supplier);
        vm.expectRevert(AegisMarketV2.UnsupportedTokenBehavior.selector);
        market.deposit(100e18);

        assertEq(market.supplierShares(supplier), 0);
        assertEq(token.balanceOf(address(market)), 0);
    }

    function test_DebtFreeCollateralWithdrawalDoesNotNeedOracle() public {
        vm.prank(borrower);
        market.supplyCollateral{value: 1 ether}();
        oracle.setPrice(0);

        uint256 balanceBefore = borrower.balance;
        vm.prank(borrower);
        market.withdrawCollateral(0.4 ether);

        assertEq(borrower.balance, balanceBefore + 0.4 ether);
        assertEq(market.collateral(borrower), 0.6 ether);
    }

    function test_DebtPositionCannotWithdrawIntoUnhealthyState() public {
        _deposit(2_000e18);
        _openPosition(1_000e18);

        vm.prank(borrower);
        vm.expectRevert(AegisMarketV2.UnhealthyPosition.selector);
        market.withdrawCollateral(0.5 ether);
    }

    function test_AccrualIsCappedAndMustBeCaughtUpBeforeUserActions() public {
        _deposit(2_000e18);
        _openPosition(1_000e18);
        uint256 start = market.lastAccrual();
        vm.warp(start + 45 days);

        vm.prank(borrower);
        vm.expectRevert(AegisMarketV2.AccrualBehind.selector);
        market.repay(1e18);
        assertEq(market.lastAccrual(), start);

        market.accrueInterest();
        assertEq(market.lastAccrual(), start + 30 days);
        market.accrueInterest();
        assertEq(market.lastAccrual(), block.timestamp);
    }

    function testFuzz_BorrowAndFullRepay(uint96 rawAmount) public {
        _deposit(10_000e18);
        uint256 amount = bound(uint256(rawAmount), 1e12, 1_500e18);

        vm.prank(borrower);
        market.supplyCollateral{value: 1 ether}();
        vm.prank(borrower);
        market.borrow(amount);

        uint256 debt = market.debtOf(borrower);
        vm.prank(borrower);
        uint256 repaid = market.repay(debt);

        assertEq(repaid, debt);
        assertEq(market.debtOf(borrower), 0);
        assertEq(market.borrowerDebtShares(borrower), 0);
    }

    function testFuzz_IndexAndDebtNeverDecreaseAfterAccrual(uint32 elapsed) public {
        _deposit(2_000e18);
        _openPosition(1_000e18);
        elapsed = uint32(bound(uint256(elapsed), 1, 30 days));

        uint256 indexBefore = market.borrowIndex();
        uint256 debtBefore = market.totalDebt();
        vm.warp(block.timestamp + elapsed);
        market.accrueInterest();

        assertGe(market.borrowIndex(), indexBefore);
        assertGe(market.totalDebt(), debtBefore);
    }

    function test_FeeOnTransferTokenRejectedOnRepaymentAndRollsBackDebt() public {
        _deposit(2_000e18);
        _openPosition(500e18);
        uint256 debtBefore = market.debtOf(borrower);
        token.setFeeOnTransfer(true);

        vm.prank(borrower);
        vm.expectRevert(AegisMarketV2.UnsupportedTokenBehavior.selector);
        market.repay(100e18);

        assertEq(market.debtOf(borrower), debtBefore);
    }

    function test_ERC20CallbackCannotReenterSupplierWithdrawal() public {
        token.configureCallback(
            address(market),
            abi.encodeWithSelector(AegisMarketV2.redeem.selector, uint256(1e18))
        );

        _deposit(100e18);

        assertTrue(token.callbackAttempted());
        assertFalse(token.callbackSucceeded());
        assertEq(
            bytes4(token.callbackResult()),
            bytes4(keccak256("ReentrancyGuardReentrantCall()"))
        );
    }

    function test_RejectingEthReceiverRollsBackCollateralWithdrawal() public {
        V2RejectingEthReceiver receiver = new V2RejectingEthReceiver(market);
        receiver.supply{value: 1 ether}();

        vm.expectRevert(AegisMarketV2.NativeTransferFailed.selector);
        receiver.withdraw(0.25 ether);

        assertEq(market.collateral(address(receiver)), 1 ether);
    }

    function test_ReentrantEthReceiverCannotWithdrawTwice() public {
        V2ReenteringEthReceiver receiver = new V2ReenteringEthReceiver(market);
        receiver.supply{value: 1 ether}();

        receiver.withdraw(0.4 ether);

        assertTrue(receiver.reentryAttempted());
        assertFalse(receiver.reentrySucceeded());
        assertEq(market.collateral(address(receiver)), 0.6 ether);
        assertEq(address(receiver).balance, 0.4 ether);
    }



    function test_RateModelUsesBaseKinkAndHighUtilizationSegments() public {
        _deposit(1_000e18);
        assertEq(market.currentBorrowRatePerSecond(), 1e9);

        vm.prank(borrower);
        market.supplyCollateral{value: 1 ether}();
        vm.prank(borrower);
        market.borrow(800e18);

        // Utilization is exactly at the 80% kink: base + slope 1.
        assertEq(market.currentBorrowRatePerSecond(), 3e9);

        vm.prank(borrower);
        market.borrow(200e18);

        // No unreserved cash remains, so utilization is 100%: base + both slopes.
        assertEq(market.availableLiquidity(), 0);
        assertEq(market.currentBorrowRatePerSecond(), 8e9);
    }

    function testFuzz_LiquidationNeverSeizesMoreThanCollateral(
        uint96 rawPrice,
        uint96 rawRequestedRepay
    ) public {
        _deposit(2_000e18);
        _openPosition(1_500e18);

        uint256 price = bound(uint256(rawPrice), 500e18, 1_800e18);
        uint256 requested = bound(uint256(rawRequestedRepay), 1e12, 1_000e18);
        oracle.setPrice(price);

        uint256 collateralBefore = market.collateral(borrower);
        uint256 debtBefore = market.debtOf(borrower);
        vm.prank(liquidator);
        (uint256 repaid, uint256 seized) = market.liquidate(borrower, requested);

        assertGt(repaid, 0);
        assertGt(seized, 0);
        assertLe(seized, collateralBefore);
        assertEq(market.collateral(borrower), collateralBefore - seized);
        assertLt(market.debtOf(borrower), debtBefore);
    }

}

contract AegisV2InvariantHandler is Test {
    V2MockDebt internal immutable token;
    V2MockOracle internal immutable oracle;
    AegisMarketV2 internal immutable market;

    address[3] internal suppliers = [
        address(0x5150), address(0x5152), address(0x5153)
    ];
    address[3] internal borrowers = [
        address(0xB0B), address(0xB0C), address(0xB0D)
    ];

    constructor(V2MockDebt token_, V2MockOracle oracle_, AegisMarketV2 market_) {
        token = token_;
        oracle = oracle_;
        market = market_;
    }

    function supplierAt(uint256 index) external view returns (address) {
        return suppliers[index];
    }

    function borrowerAt(uint256 index) external view returns (address) {
        return borrowers[index];
    }

    function deposit(uint8 rawSupplier, uint96 rawAmount) external {
        address account = suppliers[bound(uint256(rawSupplier), 0, suppliers.length - 1)];
        uint256 amount = bound(uint256(rawAmount), 1e12, 500e18);
        token.mint(account, amount);
        vm.prank(account);
        token.approve(address(market), type(uint256).max);
        vm.prank(account);
        try market.deposit(amount) {} catch {}
    }

    function supplyCollateral(uint8 rawBorrower, uint96 rawAmount) external {
        address account = borrowers[bound(uint256(rawBorrower), 0, borrowers.length - 1)];
        uint256 amount = bound(uint256(rawAmount), 1e12, 1 ether);
        vm.deal(account, account.balance + amount);
        vm.prank(account);
        market.supplyCollateral{value: amount}();
    }

    function borrow(uint8 rawBorrower, uint96 rawAmount) external {
        address account = borrowers[bound(uint256(rawBorrower), 0, borrowers.length - 1)];
        uint256 value = market.collateral(account) * oracle.price() / 1e18;
        uint256 limit = value * market.loanToValueBps() / 10_000;
        uint256 currentDebt = market.debtOf(account);
        uint256 available = market.availableLiquidity();
        if (limit <= currentDebt || available == 0) return;
        uint256 room = limit - currentDebt;
        if (room > available) room = available;
        uint256 amount = bound(uint256(rawAmount), 1, room);
        vm.prank(account);
        try market.borrow(amount) {} catch {}
    }

    function repay(uint8 rawBorrower, uint96 rawAmount) external {
        address account = borrowers[bound(uint256(rawBorrower), 0, borrowers.length - 1)];
        uint256 outstanding = market.debtOf(account);
        if (outstanding == 0) return;
        uint256 amount = bound(uint256(rawAmount), 1, outstanding);
        token.mint(account, amount);
        vm.prank(account);
        token.approve(address(market), type(uint256).max);
        vm.prank(account);
        try market.repay(amount) {} catch {}
    }

    function withdrawCollateral(uint8 rawBorrower, uint96 rawAmount) external {
        address account = borrowers[bound(uint256(rawBorrower), 0, borrowers.length - 1)];
        uint256 current = market.collateral(account);
        if (current == 0) return;
        uint256 amount = bound(uint256(rawAmount), 1, current);
        vm.prank(account);
        try market.withdrawCollateral(amount) {} catch {}
    }

    function redeem(uint8 rawSupplier, uint96 rawShares) external {
        address account = suppliers[bound(uint256(rawSupplier), 0, suppliers.length - 1)];
        uint256 shares = market.supplierShares(account);
        if (shares == 0) return;
        uint256 amount = bound(uint256(rawShares), 1, shares);
        vm.prank(account);
        try market.redeem(amount) {} catch {}
    }

    function accrue(uint32 rawElapsed) external {
        uint256 elapsed = bound(uint256(rawElapsed), 1, 30 days);
        vm.warp(block.timestamp + elapsed);
        market.accrueInterest();
    }
}

contract AegisMarketV2InvariantTest is StdInvariant, Test {
    V2MockDebt internal token;
    V2MockOracle internal oracle;
    AegisMarketV2 internal market;
    AegisV2InvariantHandler internal handler;

    address[3] internal suppliers = [
        address(0x5150), address(0x5152), address(0x5153)
    ];
    address[3] internal borrowers = [
        address(0xB0B), address(0xB0C), address(0xB0D)
    ];
    address internal constant GUARDIAN = address(0x6A);

    function setUp() public {
        token = new V2MockDebt();
        oracle = new V2MockOracle();

        AegisMarketV2.RiskConfig memory risk = AegisMarketV2.RiskConfig({
            loanToValueBps: 7_500,
            liquidationThresholdBps: 8_000,
            liquidationBonusBps: 500,
            closeFactorBps: 5_000,
            reserveFactorBps: 1_000
        });
        AegisMarketV2.RateModel memory rates = AegisMarketV2.RateModel({
            baseRatePerSecond: 1e9,
            slope1PerSecond: 2e9,
            slope2PerSecond: 5e9,
            kinkBps: 8_000,
            maxRatePerSecond: 1e10
        });
        market = new AegisMarketV2(
            token, oracle, address(this), GUARDIAN, risk, rates
        );

        token.mint(suppliers[0], 10_000e18);
        vm.prank(suppliers[0]);
        token.approve(address(market), type(uint256).max);
        vm.prank(suppliers[0]);
        market.deposit(5_000e18);

        handler = new AegisV2InvariantHandler(token, oracle, market);
        targetContract(address(handler));
    }

    function invariant_TotalSupplierSharesMatchSumOfAllSuppliers() public view {
        uint256 sum;
        for (uint256 i; i < suppliers.length; ++i) {
            sum += market.supplierShares(suppliers[i]);
        }
        assertEq(market.totalSupplierShares(), sum);
    }

    function invariant_TotalDebtSharesMatchSumOfAllBorrowers() public view {
        uint256 sum;
        for (uint256 i; i < borrowers.length; ++i) {
            sum += market.borrowerDebtShares(borrowers[i]);
        }
        assertEq(market.totalDebtShares(), sum);
    }

    function invariant_PrincipalNeverExceedsEachBorrowersIndexedDebt() public view {
        for (uint256 i; i < borrowers.length; ++i) {
            assertLe(market.principalOwed(borrowers[i]), market.debtOf(borrowers[i]));
        }
    }

    function invariant_ReserveCashIsBackedByReserveBookAndTokenCash() public view {
        assertLe(market.reserveCash(), market.protocolReserves());
        assertLe(market.reserveCash(), token.balanceOf(address(market)));
    }

    function invariant_AssetsReconcileToCashPlusDebtLessReserves() public view {
        assertEq(
            market.totalAssets() + market.protocolReserves(),
            token.balanceOf(address(market)) + market.totalDebt()
        );
    }
}

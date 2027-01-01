// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {IPriceOracle} from "./interfaces/IPriceOracle.sol";

/// @title AegisMarketV2
/// @notice Isolated ETH-collateral / ERC20-debt lending market with lender shares and indexed debt.
/// @dev Research implementation. Exact-transfer, non-rebasing 18-decimal debt tokens only.
///      This contract has not received an independent security audit and is not production approved.
contract AegisMarketV2 is ReentrancyGuard {
    using SafeERC20 for IERC20;

    uint256 public constant BPS = 10_000;
    uint256 public constant WAD = 1e18;
    uint256 public constant MAX_ACCRUAL_STEP = 30 days;
    uint256 public constant MAX_RATE_PER_SECOND = 1e11;

    struct RiskConfig {
        uint16 loanToValueBps;
        uint16 liquidationThresholdBps;
        uint16 liquidationBonusBps;
        uint16 closeFactorBps;
        uint16 reserveFactorBps;
    }

    /// @dev Rates are WAD-scaled per-second rates. They must be <= MAX_RATE_PER_SECOND.
    struct RateModel {
        uint256 baseRatePerSecond;
        uint256 slope1PerSecond;
        uint256 slope2PerSecond;
        uint16 kinkBps;
        uint256 maxRatePerSecond;
    }

    IERC20 public immutable debtToken;
    IPriceOracle public immutable oracle;

    uint16 public immutable loanToValueBps;
    uint16 public immutable liquidationThresholdBps;
    uint16 public immutable liquidationBonusBps;
    uint16 public immutable closeFactorBps;
    uint16 public immutable reserveFactorBps;

    uint256 public immutable baseRatePerSecond;
    uint256 public immutable slope1PerSecond;
    uint256 public immutable slope2PerSecond;
    uint16 public immutable kinkBps;
    uint256 public immutable maxRatePerSecond;

    address public owner;
    address public guardian;

    uint256 public borrowIndex = WAD;
    uint256 public lastAccrual;
    uint256 public totalDebtShares;
    uint256 public totalSupplierShares;
    uint256 public protocolReserves;
    uint256 public reserveCash;
    uint256 public uncoveredBadDebt;

    mapping(address account => uint256 shares) public supplierShares;
    mapping(address account => uint256 shares) public borrowerDebtShares;
    mapping(address account => uint256 amount) public principalOwed;
    mapping(address account => uint256 amount) public collateral;

    bool public borrowingPaused;
    bool public supplierWithdrawalsPaused;
    bool public collateralWithdrawalsPaused;

    error InvalidConfiguration();
    error Unauthorized();
    error ZeroAmount();
    error InvalidPrice();
    error InsufficientLiquidity();
    error InsufficientShares();
    error InsufficientCollateral();
    error UnhealthyPosition();
    error HealthyPosition();
    error SelfLiquidation();
    error InsufficientCollateralForLiquidation();
    error NativeTransferFailed();
    error DirectEtherNotAccepted();
    error UnsupportedTokenBehavior();
    error Insolvent();
    error AccountingDeficit();
    error AccrualBehind();
    error ClockWentBackwards();
    error NoBadDebtToWriteOff();

    event LiquiditySupplied(address indexed supplier, uint256 assets, uint256 shares);
    event LiquidityRedeemed(address indexed supplier, uint256 assets, uint256 shares);
    event CollateralSupplied(address indexed account, uint256 amount);
    event CollateralWithdrawn(address indexed account, uint256 amount);
    event Borrowed(address indexed account, uint256 assets, uint256 debtShares);
    event Repaid(address indexed payer, address indexed borrower, uint256 assets, uint256 interestPaid);
    event InterestAccrued(uint256 interest, uint256 reservesAdded, uint256 newBorrowIndex, uint256 lastAccrualTime);
    event Liquidated(address indexed liquidator, address indexed borrower, uint256 debtRepaid, uint256 collateralSeized);
    event BadDebtWrittenOff(address indexed borrower, uint256 debt, uint256 reservesConsumed, uint256 supplierLoss);
    event PauseStateUpdated(bool borrowing, bool supplierWithdrawals, bool collateralWithdrawals);
    event GuardianUpdated(address indexed oldGuardian, address indexed newGuardian);
    event OwnershipTransferred(address indexed oldOwner, address indexed newOwner);

    constructor(
        IERC20 debtToken_,
        IPriceOracle oracle_,
        address owner_,
        address guardian_,
        RiskConfig memory risk_,
        RateModel memory rates_
    ) {
        if (
            address(debtToken_) == address(0) || address(oracle_) == address(0)
                || owner_ == address(0) || guardian_ == address(0)
                || risk_.loanToValueBps == 0
                || risk_.loanToValueBps >= risk_.liquidationThresholdBps
                || risk_.liquidationThresholdBps >= BPS
                || risk_.liquidationBonusBps > 2_000
                || risk_.closeFactorBps == 0 || risk_.closeFactorBps > BPS
                || risk_.reserveFactorBps > 5_000
                || rates_.kinkBps == 0 || rates_.kinkBps >= BPS
                || rates_.maxRatePerSecond == 0
                || rates_.maxRatePerSecond > MAX_RATE_PER_SECOND
                || rates_.baseRatePerSecond > rates_.maxRatePerSecond
                || rates_.slope1PerSecond > rates_.maxRatePerSecond
                || rates_.slope2PerSecond > rates_.maxRatePerSecond
                || rates_.baseRatePerSecond + rates_.slope1PerSecond + rates_.slope2PerSecond
                    > rates_.maxRatePerSecond
        ) revert InvalidConfiguration();

        if (IERC20Metadata(address(debtToken_)).decimals() != 18) revert InvalidConfiguration();

        debtToken = debtToken_;
        oracle = oracle_;
        owner = owner_;
        guardian = guardian_;

        loanToValueBps = risk_.loanToValueBps;
        liquidationThresholdBps = risk_.liquidationThresholdBps;
        liquidationBonusBps = risk_.liquidationBonusBps;
        closeFactorBps = risk_.closeFactorBps;
        reserveFactorBps = risk_.reserveFactorBps;

        baseRatePerSecond = rates_.baseRatePerSecond;
        slope1PerSecond = rates_.slope1PerSecond;
        slope2PerSecond = rates_.slope2PerSecond;
        kinkBps = rates_.kinkBps;
        maxRatePerSecond = rates_.maxRatePerSecond;
        lastAccrual = block.timestamp;
    }

    // -------------------------------------------------------------------------
    // Supplier accounting
    // -------------------------------------------------------------------------

    /// @notice Supply debt-token liquidity and receive non-transferable supplier shares.
    function deposit(uint256 assets) external nonReentrant returns (uint256 shares) {
        if (assets < 1) revert ZeroAmount();
        _accrueFully();

        uint256 managed = totalAssets();
        if (totalSupplierShares == 0) {
            shares = assets;
        } else {
            if (managed < 1) revert Insolvent();
            shares = Math.mulDiv(assets, totalSupplierShares, managed);
        }
        if (shares < 1) revert ZeroAmount();

        totalSupplierShares += shares;
        supplierShares[msg.sender] += shares;
        _safeTransferFromExact(msg.sender, assets);
        emit LiquiditySupplied(msg.sender, assets, shares);
    }

    /// @notice Burn supplier shares for their pro-rata net asset value, subject to liquid cash.
    function redeem(uint256 shares) external nonReentrant returns (uint256 assets) {
        if (shares < 1) revert ZeroAmount();
        if (supplierWithdrawalsPaused) revert Unauthorized();
        _accrueFully();

        uint256 userShares = supplierShares[msg.sender];
        if (shares > userShares) revert InsufficientShares();
        uint256 managed = totalAssets();
        assets = Math.mulDiv(shares, managed, totalSupplierShares);
        if (assets < 1) revert ZeroAmount();
        if (assets > availableLiquidity()) revert InsufficientLiquidity();

        supplierShares[msg.sender] = userShares - shares;
        totalSupplierShares -= shares;
        _safeTransferExact(msg.sender, assets);
        emit LiquidityRedeemed(msg.sender, assets, shares);
    }

    /// @notice Net supplier assets: cash plus indexed debt less protocol reserve claims.
    function totalAssets() public view returns (uint256) {
        uint256 gross = debtToken.balanceOf(address(this)) + totalDebt();
        if (gross < protocolReserves) revert AccountingDeficit();
        return gross - protocolReserves;
    }

    /// @notice Cash available to suppliers and borrowers after protecting collected reserve cash.
    function availableLiquidity() public view returns (uint256) {
        uint256 cash = debtToken.balanceOf(address(this));
        return cash > reserveCash ? cash - reserveCash : 0;
    }

    // -------------------------------------------------------------------------
    // Borrower accounting
    // -------------------------------------------------------------------------

    function supplyCollateral() external payable nonReentrant {
        if (msg.value == 0) revert ZeroAmount();
        collateral[msg.sender] += msg.value;
        emit CollateralSupplied(msg.sender, msg.value);
    }

    function withdrawCollateral(uint256 amount) external nonReentrant {
        if (amount == 0) revert ZeroAmount();
        if (collateralWithdrawalsPaused) revert Unauthorized();
        _accrueFully();

        uint256 current = collateral[msg.sender];
        if (amount > current) revert InsufficientCollateral();
        collateral[msg.sender] = current - amount;

        if (debtOf(msg.sender) != 0 && !_isHealthy(msg.sender, _readPrice(), liquidationThresholdBps)) {
            revert UnhealthyPosition();
        }

        (bool ok,) = msg.sender.call{value: amount}("");
        if (!ok) revert NativeTransferFailed();
        emit CollateralWithdrawn(msg.sender, amount);
    }

    function borrow(uint256 assets) external nonReentrant returns (uint256 shares) {
        if (assets < 1) revert ZeroAmount();
        if (borrowingPaused) revert Unauthorized();
        _accrueFully();

        if (assets > availableLiquidity()) revert InsufficientLiquidity();
        uint256 price = _readPrice();
        uint256 collateralValue = Math.mulDiv(collateral[msg.sender], price, WAD);
        uint256 maxDebt = Math.mulDiv(collateralValue, loanToValueBps, BPS);
        uint256 oldDebt = debtOf(msg.sender);
        if (oldDebt + assets > maxDebt) revert InsufficientCollateral();

        shares = Math.mulDiv(assets, WAD, borrowIndex, Math.Rounding.Ceil);
        if (shares < 1) revert ZeroAmount();

        borrowerDebtShares[msg.sender] += shares;
        totalDebtShares += shares;

        // Treat share-creation rounding as principal, not as immediately accrued interest.
        uint256 newDebt = debtOf(msg.sender);
        if (newDebt > maxDebt) revert InsufficientCollateral();
        principalOwed[msg.sender] += newDebt - oldDebt;

        _safeTransferExact(msg.sender, assets);
        emit Borrowed(msg.sender, assets, shares);
    }

    function repay(uint256 requestedAssets) external nonReentrant returns (uint256 repaid) {
        if (requestedAssets == 0) revert ZeroAmount();
        _accrueFully();

        uint256 interestPaid;
        (repaid, interestPaid) = _reduceDebt(msg.sender, requestedAssets);
        _recordCollectedReserveCash(interestPaid);
        _safeTransferFromExact(msg.sender, repaid);
        emit Repaid(msg.sender, msg.sender, repaid, interestPaid);
    }

    function debtOf(address account) public view returns (uint256) {
        return Math.mulDiv(
            borrowerDebtShares[account], borrowIndex, WAD, Math.Rounding.Ceil
        );
    }

    function totalDebt() public view returns (uint256) {
        return Math.mulDiv(totalDebtShares, borrowIndex, WAD, Math.Rounding.Ceil);
    }

    function isHealthy(address account) external view returns (bool) {
        if (debtOf(account) == 0) return true;
        return _isHealthy(account, _readPrice(), liquidationThresholdBps);
    }

    // -------------------------------------------------------------------------
    // Liquidation and loss recognition
    // -------------------------------------------------------------------------

    function liquidate(address borrower, uint256 requestedRepay)
        external
        nonReentrant
        returns (uint256 repaid, uint256 seized)
    {
        if (requestedRepay == 0) revert ZeroAmount();
        if (borrower == msg.sender) revert SelfLiquidation();
        _accrueFully();

        uint256 price = _readPrice();
        uint256 outstanding = debtOf(borrower);
        if (outstanding == 0 || _isHealthy(borrower, price, liquidationThresholdBps)) {
            revert HealthyPosition();
        }

        uint256 closeLimit = Math.mulDiv(outstanding, closeFactorBps, BPS, Math.Rounding.Ceil);
        uint256 borrowerCollateral = collateral[borrower];
        uint256 collateralValue = Math.mulDiv(borrowerCollateral, price, WAD);
        uint256 collateralLimit = Math.mulDiv(collateralValue, BPS, BPS + liquidationBonusBps);

        uint256 maximum = outstanding;
        if (closeLimit < maximum) maximum = closeLimit;
        if (collateralLimit < maximum) maximum = collateralLimit;
        if (maximum == 0) revert InsufficientCollateralForLiquidation();

        uint256 target = requestedRepay < maximum ? requestedRepay : maximum;
        bool exhaustCollateral = target == collateralLimit && collateralLimit <= closeLimit
            && collateralLimit <= outstanding;

        uint256 interestPaid;
        (repaid, interestPaid) = _reduceDebt(borrower, target);
        if (exhaustCollateral) {
            seized = borrowerCollateral;
        } else {
            uint256 baseCollateral = Math.mulDiv(repaid, WAD, price);
            seized = Math.mulDiv(baseCollateral, BPS + liquidationBonusBps, BPS);
            if (seized > borrowerCollateral) revert InsufficientCollateralForLiquidation();
        }

        collateral[borrower] = borrowerCollateral - seized;
        _recordCollectedReserveCash(interestPaid);
        _safeTransferFromExact(msg.sender, repaid);

        (bool ok,) = msg.sender.call{value: seized}("");
        if (!ok) revert NativeTransferFailed();

        emit Liquidated(msg.sender, borrower, repaid, seized);
    }

    /// @notice Permissionless once all collateral is exhausted; reserves absorb losses first.
    function writeOffBadDebt(address borrower)
        external
        nonReentrant
        returns (uint256 badDebt, uint256 reservesUsed, uint256 supplierLoss)
    {
        _accrueFully();
        if (collateral[borrower] != 0 || borrowerDebtShares[borrower] == 0) {
            revert NoBadDebtToWriteOff();
        }

        badDebt = debtOf(borrower);
        uint256 sharesToWriteOff = borrowerDebtShares[borrower];
        borrowerDebtShares[borrower] = 0;
        totalDebtShares -= sharesToWriteOff;
        principalOwed[borrower] = 0;

        reservesUsed = badDebt < protocolReserves ? badDebt : protocolReserves;
        protocolReserves -= reservesUsed;
        uint256 cashReservesUsed = reserveCash < reservesUsed ? reserveCash : reservesUsed;
        reserveCash -= cashReservesUsed;
        supplierLoss = badDebt - reservesUsed;
        uncoveredBadDebt += supplierLoss;

        emit BadDebtWrittenOff(borrower, badDebt, reservesUsed, supplierLoss);
    }

    // -------------------------------------------------------------------------
    // Interest accrual
    // -------------------------------------------------------------------------

    /// @notice Accrue at most MAX_ACCRUAL_STEP; call repeatedly after long inactivity.
    function accrueInterest() external nonReentrant returns (uint256 interestAccrued) {
        interestAccrued = _accrueOneStep();
    }

    function currentBorrowRatePerSecond() public view returns (uint256) {
        uint256 debt = totalDebt();
        uint256 cash = availableLiquidity();
        uint256 liquidity = cash + debt;
        if (debt < 1) return baseRatePerSecond;

        uint256 utilization = Math.mulDiv(debt, BPS, liquidity);
        uint256 rate;
        if (utilization <= kinkBps) {
            rate = baseRatePerSecond + Math.mulDiv(slope1PerSecond, utilization, kinkBps);
        } else {
            rate = baseRatePerSecond + slope1PerSecond
                + Math.mulDiv(slope2PerSecond, utilization - kinkBps, BPS - kinkBps);
        }
        return rate > maxRatePerSecond ? maxRatePerSecond : rate;
    }

    // -------------------------------------------------------------------------
    // Emergency controls
    // -------------------------------------------------------------------------

    function pauseRiskyActions() external {
        if (msg.sender != guardian && msg.sender != owner) revert Unauthorized();
        borrowingPaused = true;
        supplierWithdrawalsPaused = true;
        collateralWithdrawalsPaused = true;
        emit PauseStateUpdated(true, true, true);
    }

    function setPauseState(bool borrowing, bool supplierWithdrawals, bool collateralWithdrawals)
        external
    {
        if (msg.sender != owner && msg.sender != guardian) revert Unauthorized();
        if (
            msg.sender == guardian
                && (!borrowing || !supplierWithdrawals || !collateralWithdrawals)
        ) revert Unauthorized();

        borrowingPaused = borrowing;
        supplierWithdrawalsPaused = supplierWithdrawals;
        collateralWithdrawalsPaused = collateralWithdrawals;
        emit PauseStateUpdated(borrowing, supplierWithdrawals, collateralWithdrawals);
    }

    function setGuardian(address newGuardian) external {
        if (msg.sender != owner) revert Unauthorized();
        if (newGuardian == address(0)) revert InvalidConfiguration();
        address oldGuardian = guardian;
        guardian = newGuardian;
        emit GuardianUpdated(oldGuardian, newGuardian);
    }

    function transferOwnership(address newOwner) external {
        if (msg.sender != owner) revert Unauthorized();
        if (newOwner == address(0)) revert InvalidConfiguration();
        address oldOwner = owner;
        owner = newOwner;
        emit OwnershipTransferred(oldOwner, newOwner);
    }

    // -------------------------------------------------------------------------
    // Internal accounting
    // -------------------------------------------------------------------------

    function _reduceDebt(address borrower, uint256 maximumPayment)
        internal
        returns (uint256 repaid, uint256 interestPaid)
    {
        uint256 oldShares = borrowerDebtShares[borrower];
        uint256 oldDebt = debtOf(borrower);
        if (oldShares == 0 || oldDebt == 0) revert ZeroAmount();

        uint256 newShares;
        if (maximumPayment >= oldDebt) {
            newShares = 0;
            repaid = oldDebt;
        } else {
            uint256 targetDebt = oldDebt - maximumPayment;
            newShares = Math.mulDiv(targetDebt, WAD, borrowIndex, Math.Rounding.Ceil);
            if (newShares >= oldShares) revert ZeroAmount();
            uint256 newDebt = Math.mulDiv(newShares, borrowIndex, WAD, Math.Rounding.Ceil);
            repaid = oldDebt - newDebt;
        }
        if (repaid == 0) revert ZeroAmount();

        uint256 principal = principalOwed[borrower];
        uint256 accruedInterest = oldDebt > principal ? oldDebt - principal : 0;
        interestPaid = repaid < accruedInterest ? repaid : accruedInterest;
        uint256 principalPaid = repaid - interestPaid;

        borrowerDebtShares[borrower] = newShares;
        totalDebtShares -= oldShares - newShares;
        principalOwed[borrower] = principal - principalPaid;
    }

    function _recordCollectedReserveCash(uint256 interestPaid) internal {
        if (interestPaid == 0) return;
        uint256 reservePortion = Math.mulDiv(interestPaid, reserveFactorBps, BPS);
        uint256 uncollectedReserveBook = protocolReserves > reserveCash
            ? protocolReserves - reserveCash
            : 0;
        if (reservePortion > uncollectedReserveBook) reservePortion = uncollectedReserveBook;
        reserveCash += reservePortion;
    }

    function _accrueFully() internal {
        if (block.timestamp < lastAccrual) revert ClockWentBackwards();
        _accrueOneStep();
        if (lastAccrual < block.timestamp) revert AccrualBehind();
    }

    function _accrueOneStep() internal returns (uint256 interestAccrued) {
        if (block.timestamp < lastAccrual) revert ClockWentBackwards();
        if (block.timestamp <= lastAccrual) return 0;

        if (totalDebtShares == 0) {
            lastAccrual = block.timestamp;
            return 0;
        }

        uint256 elapsed = block.timestamp - lastAccrual;
        if (elapsed > MAX_ACCRUAL_STEP) elapsed = MAX_ACCRUAL_STEP;

        uint256 debtBefore = totalDebt();
        uint256 rateTime = currentBorrowRatePerSecond() * elapsed;
        uint256 indexIncrease = Math.mulDiv(borrowIndex, rateTime, WAD);
        if (indexIncrease != 0) borrowIndex += indexIncrease;

        uint256 debtAfter = totalDebt();
        interestAccrued = debtAfter - debtBefore;
        uint256 reservesAdded = Math.mulDiv(interestAccrued, reserveFactorBps, BPS);
        protocolReserves += reservesAdded;
        lastAccrual += elapsed;

        emit InterestAccrued(interestAccrued, reservesAdded, borrowIndex, lastAccrual);
    }

    function _isHealthy(address account, uint256 price, uint16 thresholdBps)
        internal
        view
        returns (bool)
    {
        uint256 debt = debtOf(account);
        if (debt == 0) return true;
        uint256 value = Math.mulDiv(collateral[account], price, WAD);
        return debt <= Math.mulDiv(value, thresholdBps, BPS);
    }

    function _readPrice() internal view returns (uint256 price) {
        price = oracle.getPrice();
        if (price == 0) revert InvalidPrice();
    }

    /// @dev Exact-transfer checks deliberately reject fee-on-transfer and rebasing tokens.
    function _safeTransferExact(address recipient, uint256 amount) internal {
        uint256 marketBefore = debtToken.balanceOf(address(this));
        uint256 recipientBefore = debtToken.balanceOf(recipient);
        debtToken.safeTransfer(recipient, amount);
        uint256 marketAfter = debtToken.balanceOf(address(this));
        uint256 recipientAfter = debtToken.balanceOf(recipient);
        if (
            marketAfter > marketBefore || marketBefore - marketAfter != amount
                || recipientAfter < recipientBefore || recipientAfter - recipientBefore != amount
        ) revert UnsupportedTokenBehavior();
    }

    function _safeTransferFromExact(address payer, uint256 amount) internal {
        uint256 marketBefore = debtToken.balanceOf(address(this));
        uint256 payerBefore = debtToken.balanceOf(payer);
        debtToken.safeTransferFrom(payer, address(this), amount);
        uint256 marketAfter = debtToken.balanceOf(address(this));
        uint256 payerAfter = debtToken.balanceOf(payer);
        if (
            marketAfter < marketBefore || marketAfter - marketBefore != amount
                || payerAfter > payerBefore || payerBefore - payerAfter != amount
        ) revert UnsupportedTokenBehavior();
    }

    receive() external payable {
        revert DirectEtherNotAccepted();
    }
}

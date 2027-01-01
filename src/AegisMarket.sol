// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {IPriceOracle} from "./interfaces/IPriceOracle.sol";

/// @title AegisMarket
/// @notice Single-market ETH-collateral / 18-decimal ERC20 debt MVP.
/// @dev No interest accrual, liquidation auction, reserve accounting, or admin controls are included yet.
contract AegisMarket is ReentrancyGuard {
    using SafeERC20 for IERC20;

    uint256 public constant BPS = 10_000;
    uint256 public constant WAD = 1e18;

    IERC20 public immutable debtToken;
    IPriceOracle public immutable oracle;
    uint16 public immutable loanToValueBps;
    uint16 public immutable liquidationThresholdBps;
    uint16 public immutable liquidationBonusBps;
    uint16 public immutable closeFactorBps;

    mapping(address account => uint256 amount) public collateral;
    mapping(address account => uint256 amount) public debt;

    error InvalidConfiguration();
    error ZeroAmount();
    error InvalidPrice();
    error InsufficientCollateral();
    error UnhealthyPosition();
    error HealthyPosition();
    error InsufficientCollateralForLiquidation();
    error NativeTransferFailed();
    error SelfLiquidation();
    error UnsupportedTokenBehavior();

    event CollateralSupplied(address indexed account, uint256 amount);
    event CollateralWithdrawn(address indexed account, uint256 amount);
    event Borrowed(address indexed account, uint256 amount);
    event Repaid(address indexed payer, address indexed borrower, uint256 amount);
    event Liquidated(
        address indexed liquidator,
        address indexed borrower,
        uint256 debtRepaid,
        uint256 collateralSeized
    );

    constructor(
        IERC20 debtToken_,
        IPriceOracle oracle_,
        uint16 loanToValueBps_,
        uint16 liquidationThresholdBps_,
        uint16 liquidationBonusBps_,
        uint16 closeFactorBps_
    ) {
        if (
            address(debtToken_) == address(0) || address(oracle_) == address(0)
                || loanToValueBps_ == 0 || loanToValueBps_ >= liquidationThresholdBps_
                || liquidationThresholdBps_ >= BPS || liquidationBonusBps_ > 2_000
                || closeFactorBps_ == 0 || closeFactorBps_ > BPS
        ) revert InvalidConfiguration();

        // This MVP deliberately assumes an 18-decimal debt asset.
        if (IERC20Metadata(address(debtToken_)).decimals() != 18) revert InvalidConfiguration();

        debtToken = debtToken_;
        oracle = oracle_;
        loanToValueBps = loanToValueBps_;
        liquidationThresholdBps = liquidationThresholdBps_;
        liquidationBonusBps = liquidationBonusBps_;
        closeFactorBps = closeFactorBps_;
    }

    function supplyCollateral() external payable nonReentrant {
        if (msg.value == 0) revert ZeroAmount();
        collateral[msg.sender] += msg.value;
        emit CollateralSupplied(msg.sender, msg.value);
    }

    function withdrawCollateral(uint256 amount) external nonReentrant {
        if (amount == 0) revert ZeroAmount();
        uint256 current = collateral[msg.sender];
        if (amount > current) revert InsufficientCollateral();

        collateral[msg.sender] = current - amount;
        // A debt-free account has no solvency constraint; do not make its exit
        // depend on an oracle that may be stale or unavailable.
        if (debt[msg.sender] != 0 && !_isHealthy(msg.sender, _readPrice())) {
            revert UnhealthyPosition();
        }

        (bool ok,) = msg.sender.call{value: amount}("");
        if (!ok) revert NativeTransferFailed();
        emit CollateralWithdrawn(msg.sender, amount);
    }

    function borrow(uint256 amount) external nonReentrant {
        if (amount == 0) revert ZeroAmount();
        uint256 newDebt = debt[msg.sender] + amount;
        uint256 price = _readPrice();
        uint256 collateralValue = Math.mulDiv(collateral[msg.sender], price, WAD);
        uint256 maxDebt = Math.mulDiv(collateralValue, loanToValueBps, BPS);
        if (newDebt > maxDebt) revert InsufficientCollateral();

        debt[msg.sender] = newDebt;
        _safeTransferExact(msg.sender, amount);
        emit Borrowed(msg.sender, amount);
    }

    function repay(uint256 amount) external nonReentrant returns (uint256 repaid) {
        if (amount == 0) revert ZeroAmount();
        uint256 outstanding = debt[msg.sender];
        repaid = amount > outstanding ? outstanding : amount;
        if (repaid == 0) revert ZeroAmount();

        debt[msg.sender] = outstanding - repaid;
        _safeTransferFromExact(msg.sender, repaid);
        emit Repaid(msg.sender, msg.sender, repaid);
    }

    function liquidate(address borrower, uint256 requestedRepay)
        external
        nonReentrant
        returns (uint256 repaid, uint256 seized)
    {
        if (requestedRepay == 0) revert ZeroAmount();
        if (borrower == msg.sender) revert SelfLiquidation();

        uint256 price = _readPrice();
        uint256 outstanding = debt[borrower];
        if (outstanding == 0 || _isHealthy(borrower, price)) revert HealthyPosition();

        uint256 closeLimit = Math.mulDiv(
            outstanding, closeFactorBps, BPS, Math.Rounding.Ceil
        );
        uint256 collateralValue = Math.mulDiv(collateral[borrower], price, WAD);
        uint256 collateralRepayLimit = Math.mulDiv(
            collateralValue, BPS, BPS + liquidationBonusBps
        );

        repaid = requestedRepay;
        if (repaid > outstanding) repaid = outstanding;
        if (repaid > closeLimit) repaid = closeLimit;
        if (repaid > collateralRepayLimit) repaid = collateralRepayLimit;
        if (repaid == 0) revert InsufficientCollateralForLiquidation();

        // Round collateral seizure down: rounding up twice can exceed the borrower's balance by 1 wei.
        uint256 baseCollateral = Math.mulDiv(repaid, WAD, price);
        seized = Math.mulDiv(
            baseCollateral, BPS + liquidationBonusBps, BPS
        );
        if (seized > collateral[borrower]) revert InsufficientCollateralForLiquidation();

        debt[borrower] = outstanding - repaid;
        collateral[borrower] -= seized;
        _safeTransferFromExact(msg.sender, repaid);

        (bool ok,) = msg.sender.call{value: seized}("");
        if (!ok) revert NativeTransferFailed();

        emit Liquidated(msg.sender, borrower, repaid, seized);
    }

    function isHealthy(address account) external view returns (bool) {
        return _isHealthy(account, _readPrice());
    }

    function accountValues(address account)
        external
        view
        returns (uint256 collateralAmount, uint256 debtAmount, uint256 collateralValue)
    {
        collateralAmount = collateral[account];
        debtAmount = debt[account];
        collateralValue = Math.mulDiv(collateralAmount, _readPrice(), WAD);
    }

    function _isHealthy(address account, uint256 price) internal view returns (bool) {
        if (debt[account] == 0) return true;
        uint256 value = Math.mulDiv(collateral[account], price, WAD);
        uint256 borrowLimit = Math.mulDiv(value, liquidationThresholdBps, BPS);
        return debt[account] <= borrowLimit;
    }

    /// @dev This MVP intentionally supports exact-transfer, non-rebasing debt tokens only.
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

    /// @dev Reject fee-on-transfer, rebasing, or otherwise non-exact debt-token transfers.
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

    function _readPrice() internal view returns (uint256 price) {
        price = oracle.getPrice();
        if (price == 0) revert InvalidPrice();
    }
}

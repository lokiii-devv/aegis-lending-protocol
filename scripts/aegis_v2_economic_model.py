#!/usr/bin/env python3
"""Small deterministic Aegis V2 rate/reserve accounting model.

Research model only: not Solidity implementation, a solvency proof, or calibrated
market parameters. Values are integer base units; rates are annual basis points.
"""

BPS = 10_000
DAYS_PER_YEAR = 365


def borrow_rate_bps(utilization_bps: int, base: int, slope1: int, slope2: int, kink: int) -> int:
    if not 0 <= utilization_bps <= BPS or not 0 < kink < BPS:
        raise ValueError("invalid utilization or kink")
    if utilization_bps <= kink:
        return base + slope1 * utilization_bps // kink
    return base + slope1 + slope2 * (utilization_bps - kink) // (BPS - kink)


def accrue_day(debt: int, cash: int, reserves: int, reserve_factor_bps: int,
               annual_rate_bps: int) -> tuple[int, int, int]:
    if min(debt, cash, reserves, annual_rate_bps) < 0:
        raise ValueError("negative accounting input")
    if not 0 <= reserve_factor_bps <= BPS:
        raise ValueError("invalid reserve factor")
    interest = debt * annual_rate_bps // (BPS * DAYS_PER_YEAR)
    reserve_interest = interest * reserve_factor_bps // BPS
    return debt + interest, cash, reserves + reserve_interest


def apply_bad_debt(reserves: int, supplier_assets: int, loss: int) -> tuple[int, int, int]:
    if min(reserves, supplier_assets, loss) < 0:
        raise ValueError("negative accounting input")
    reserve_used = min(reserves, loss)
    remaining = loss - reserve_used
    supplier_loss = min(supplier_assets, remaining)
    uncovered = remaining - supplier_loss
    return reserves - reserve_used, supplier_assets - supplier_loss, uncovered


def main() -> None:
    base, slope1, slope2, kink = 200, 1_000, 10_000, 8_000
    rates = [borrow_rate_bps(u, base, slope1, slope2, kink) for u in (0, 4_000, 8_000, 9_000, 10_000)]
    assert rates == sorted(rates)
    assert rates[0] == base
    assert rates[-1] == base + slope1 + slope2

    debt, cash, reserves = 800_000, 200_000, 10_000
    util = debt * BPS // (debt + cash)
    rate = borrow_rate_bps(util, base, slope1, slope2, kink)
    debt_after, cash_after, reserves_after = accrue_day(debt, cash, reserves, 1_000, rate)
    assert debt_after >= debt and cash_after == cash and reserves_after >= reserves

    reserve_left, supplier_left, uncovered = apply_bad_debt(30_000, 970_000, 50_000)
    assert (reserve_left, supplier_left, uncovered) == (0, 950_000, 0)
    reserve_left, supplier_left, uncovered = apply_bad_debt(10_000, 20_000, 50_000)
    assert (reserve_left, supplier_left, uncovered) == (0, 0, 20_000)

    print("utilization_bps,borrow_rate_bps")
    for u, r in zip((0, 4_000, 8_000, 9_000, 10_000), rates):
        print(f"{u},{r}")
    print(f"one_day_utilization_bps={util},rate_bps={rate},debt_after={debt_after},reserve_after={reserves_after}")
    print("PASS: monotonic kink curve, nonnegative accrual, reserve-first loss waterfall")
    print("LIMIT: deterministic accounting illustration only; not a contract test or solvency proof")


if __name__ == "__main__":
    main()

# Investment tracking, phase 3: fixed and recurring deposits

Status: draft for review. Nothing is implemented. Builds on [phase 1](investment-tracking-phase-1.md).

## Goal

The user enters a deposit's terms once; the app shows its value each day and reminds them at maturity. Everything is calculated on the device, so it works offline.

**In scope:** cumulative FDs, payout FDs, RDs, maturity date and reminder, closing a deposit.

**Not in scope:** TDS and tax, early-closure penalties, partial withdrawals, automatic renewal, fetching bank rates.

## Data model

`InvestmentType` gets `recurringDeposit`, appended after `other` because the values are stored as integers.

New nullable columns on `Investments`:

| Column | Notes |
|---|---|
| `interestRate` | Annual, percent. Null means valued by hand |
| `compounding` | `quarterly` (default), `monthly`, `halfYearly`, `yearly`, `simple` |
| `paysOutInterest` | FD only: interest is paid to the account instead of being added |
| `startDate`, `maturityDate` | |
| `maturityAmount` | Optional, from the bank's receipt |
| `installmentAmount`, `openingInstallments` | RD only: instalments paid before tracking |

These need their own migration, since schema 48 is used by phase 2.

## Value

With annual rate `r`, `n` compounding periods a year, and `t` years from the date money went in until today or maturity, whichever is earlier:

- **Cumulative FD:** `principal × (1 + r/n)^(n×t)`. With `simple`: `principal × (1 + r×t)`.
- **Payout FD:** the value stays at the principal. Record each interest payment as ordinary income.
- **RD:** the same formula applied to each instalment from its own date, then added up. Instalments paid before tracking are dated monthly from `startDate`.

Banks differ in day counting and rounding, so label the value "estimated". If `maturityAmount` is entered, show it beside the maturity date, and use it as the value from that date.

As in phase 2, the value is calculated when read, so net worth and the widgets use the same function.

## Recurring deposit instalments

Cashew already repeats transactions. Creating an RD creates a monthly repeating transaction on the funding account, linked by `investmentFk`, ending at maturity.

- Only paid instalments count, as in phase 1. A missed one stays upcoming.
- The existing setting for paying upcoming transactions automatically applies.
- Repeats are category `"0"`, so they are not counted as spending.

A test must confirm that each repeat keeps `investmentFk`.

## Maturity

- A notification on the maturity date, using the app's existing notifications.
- The deposit is marked "Matured" and stops growing.
- **Close deposit** asks for the amount received, records it as money back into the account, and archives the deposit. The amount is pre-filled with the estimate or `maturityAmount`.
- A renewal is closing the old deposit and adding a new one.

## Screens

Add or edit shows the deposit fields in place of "Current value". Detail shows principal, interest so far, rate, maturity date and days left. Invest, withdraw and update value are hidden; an FD is one amount, and an RD grows by its instalments.

## Tests

- Each compounding option, payout FD, and a deposit past maturity.
- RD with instalments before and after tracking, and a missed one.
- Closing gives the right account balance and net worth.
- Sync carries the new fields.

## Build order

1. Fields and value calculation.
2. RD repeating instalments.
3. Screens.
4. Maturity reminder and closing.

## Open question

On closing, the whole amount is recorded as money back, so the interest is not counted as income in Cashew's income totals. Recording the interest as a separate income transaction would include it. Which do you want?

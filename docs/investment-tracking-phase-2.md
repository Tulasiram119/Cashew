# Investment tracking, phase 2: automatic mutual fund prices

Status: implemented, Android is the target (the web build is not used). Builds on [phase 1](investment-tracking-phase-1.md).

## Goal

The user enters the units they hold; the app keeps the value and gain current using the daily NAV. Indian mutual funds only.

**In scope:** picking a fund, units, daily price refresh, showing the price date, offline use.

**Not in scope:** stocks, ETFs traded at market price, fixed deposit interest, price history and charts, XIRR, importing fund statements, SIP automation, live intraday prices (a NAV is published once a day).

## Price source

`https://portal.amfiindia.com/spages/NAVAll.txt`, one text file with every scheme, about 1.5 MB. Checked on 27 December 2026 (start of the file only):

```
Scheme Code;ISIN Div Payout/ ISIN Growth;ISIN Div Reinvestment;Scheme Name;Plan;Option;Net Asset Value;Date
135762;INF846K01WO1;-;Axis Children's Fund;Direct Plan;Growth Option;31.4089;24-Dec-2026
```

- Category and fund house names appear as lines without `;`, and there are blank lines.
- `Plan` and `Option` can be empty. A missing ISIN is `-`.
- Some NAVs are `0`. Old schemes stay in the file with old dates.
- Dates are `dd-MMM-yyyy` with English month names.

The whole file is downloaded and filtered on the device, so AMFI does not learn which funds the user holds.

Parse by header names, not positions, and reject the whole file if an expected header is missing. Skip rows whose NAV is not a number above zero.

**Web build:** not used. The response carried no `Access-Control-Allow-Origin` header, so a browser would refuse to read it.

## Data model

Phase 1 (schema 47) is merged to `main`, which publishes an APK, so this is schema 48 with its own migration.

| Where | Column | Notes |
|---|---|---|
| `Investments` | `priceCode` text, nullable | AMFI scheme code. Null means valued by hand, as in phase 1 |
| `Investments` | `openingUnits` real, default 0 | Units held before tracking began |
| `Transactions` | `investmentUnits` real, nullable | Always positive; direction comes from the amount |

New table `SecurityPrices`: `priceCode` (key), `name`, `price`, `priceDate`. The time of the last fetch is a setting.

It is a local cache: **not synced**, no delete logs. Each device fetches its own prices, so a price refresh never competes with the user's edits during sync.

## Values

For an investment with a `priceCode`:

- `units = openingUnits + sum(investmentUnits, added when amount < 0, subtracted when amount > 0)`, paid transactions only
- `value = units × price`, converted from INR to the funding account's currency

The value is calculated when read, not written back. If there is no cached price yet, `currentValue` is shown with its date. When a price first arrives it takes over.

`watchInvestmentsWithInvested` and `watchTotalOfInvestments` both need this, so it belongs in one place. The latter feeds net worth and the widgets and must also react to new prices and transactions. `changeInvestmentAmount` stops adjusting `currentValue` for priced investments.

"Net invested" is unchanged: it comes from money, not units.

## Refresh

- On app start, on opening the Investments page, and on pull to refresh (which Cashew only enables with Google backup), on its own: a failure in sign-in or sync must not stop it, and it must not block them.
- Only if at least one investment has a `priceCode`.
- Skipped if the last successful fetch was under 6 hours ago. A "Refresh price" button ignores this.
- Parse off the main thread.
- On failure, keep the cached price and say nothing on automatic refresh; show an error for the button.
- A scheme missing from the file keeps its last price. Show the price date, and mark it when older than 7 days.

The Android widgets update only when the app runs, as today. No background job in this phase.

## Screens

- **Add or edit:** for mutual funds, "Find fund" searches the downloaded file by name, showing plan and option, since each has its own code and NAV. Needs a connection. Then "Units held" replaces "Current value". "Value by hand instead" removes the link.
- **Invest or withdraw:** enter the amount, then the units allotted. Pre-fill units as amount ÷ latest NAV, editable, because the allotment date's NAV and charges differ. The statement figure is the correct one.
- **Edit a linked transaction:** a units field, since changing the amount does not change units.
- **Detail:** units, NAV, NAV date, value. "Update value" is hidden for priced investments.

Withdrawing more units than held is rejected.

## Changes by area

| Area | Change |
|---|---|
| `pubspec.yaml` | Make `http` a direct dependency (already used) |
| New `lib/struct/fundPrices.dart` | Download, parse, store |
| `lib/database/tables.dart` and generated files | Columns, table, value calculation; schema 48 files |
| `lib/widgets/navigationFramework.dart`, pull to refresh | Call the refresh |
| `lib/pages/investmentsPage.dart` | Screens above |
| `lib/pages/addTransactionPage.dart` | Keep and edit `investmentUnits` |
| Translations | New strings, English |

## Risks

1. **The file format changes or the address moves.** Values stop updating but remain visible with their date. Manual valuation is the fallback.
2. **Wrong units give a confidently wrong value.** Show units on the detail page so they can be checked against a statement.
3. **Web shows manual values only**, and may differ from the phone.
4. **Dividend payout plans:** a payout is not a withdrawal and does not change units. Record it as ordinary income. Reinvested dividends add units, which the user corrects by hand.

## Tests

- Parser: the sample above, section lines, empty plan and option, zero and non-numeric NAV, missing header.
- Units and value across buy, sell, edit, delete and a non-INR account.
- Net worth reacts to a new price.
- Refresh: throttle, failure keeps the old price, nothing fetched without priced investments.
- Sync carries `priceCode` and units, and not prices.

## Build order

1. Parser and price cache.
2. Units and value calculation, with sync.
3. Refresh triggers.
4. Screens.

## Decisions

Confirmed on 27 December 2026:

1. Manual valuation only on the web is acceptable.
2. Entering units for each purchase, with a pre-filled estimate, is acceptable.
3. Fixed and recurring deposits come next: see [phase 3](investment-tracking-phase-3.md). Stocks are later.

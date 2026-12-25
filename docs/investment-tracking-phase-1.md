# Investment tracking, phase 1: manual tracking

Status: all four build steps are implemented. Not committed or released.

## Goal

For each investment, answer two questions: how much did I put in, and what is it worth now? All values are entered by hand.

**In scope:** mutual funds, fixed deposits and "other"; adding money, withdrawing, updating the value; gain or loss; inclusion in net worth; sync and backup.

**Not in scope:** price fetching, units and NAV, interest calculation, maturity reminders, XIRR, value history charts, tax reporting, stocks as a distinct type, CSV import of investments.

## Approach

An investment is a new record, not an account. Money moving in or out is one ordinary transaction on the funding account, in the existing balance correction category (`"0"`), linked to the investment.

| Action | What is stored | Effect on net worth |
|---|---|---|
| Invest 10,000 | -10,000 on the account, `investmentFk` set | Account down 10,000, investment up 10,000 |
| Update value to 11,000 | `currentValue` on the investment | Up 1,000 |
| Withdraw 4,000 | +4,000 on the account, `investmentFk` set, value reduced | Unchanged |

Category `"0"` is already left out of income and expense totals (`onlyShowIfNotBalanceCorrection`), so investing is not counted as spending.

Alternatives rejected:

- **Investment as an account type.** Transfers would work unchanged, but put-in and gain would be mixed in one balance, and fund or deposit details have nowhere to live.
- **Standalone table with a typed "amount invested".** Simplest, but the figure drifts from the account balances and counts the money twice unless the user also records an outflow.

## Data model

Schema 46 → 47.

New table `Investments`:

| Column | Type | Notes |
|---|---|---|
| `investmentPk` | text, uuid | |
| `name` | text, `NAME_LIMIT` | |
| `type` | int enum: `mutualFund`, `fixedDeposit`, `other` | Append only |
| `walletFk` | text → `Wallets` | Funding account; sets the currency |
| `openingAmount` | real, default 0 | Money put in before tracking began; creates no transaction |
| `currentValue` | real | |
| `valueDate` | datetime | When `currentValue` was last entered by hand; invest and withdraw leave it |
| `note` | text | |
| `archived` | bool, default false | Fully withdrawn or matured |
| `order` | int | |
| `dateCreated` | datetime | |
| `dateTimeModified` | datetime, nullable | Required by sync |

New column: `Transactions.investmentFk`, nullable text.

Derived, never stored:

- `invested = openingAmount - sum(amount of paid linked transactions)`
- `gain = currentValue - invested`

After a partial withdrawal, `invested` means net money put in, and can go negative once withdrawals exceed contributions. The gain figure stays correct. Label it "net invested".

## Behaviour

- **Invest / withdraw:** creates the transaction and adjusts `currentValue` by the same amount in one database transaction. Withdrawing more than `currentValue` is allowed after a warning, and sets the value to 0.
- **Edit or delete a linked transaction:** `invested` follows automatically. `currentValue` does not; show "value last updated on <date>" so the user can correct it.
- **Account in another currency:** transactions can only use the investment's funding account in phase 1. This keeps one currency per investment.
- **Delete an investment:** ask whether to keep its transactions (clear `investmentFk`, set a new `dateTimeModified`) or delete them too.
- **Delete the funding account:** `deleteWallet` removes the account's transactions, so delete its investments as well, with delete logs, and say so in the confirmation.
- **Merge or replace the primary account** (`moveWalletTransactions`, `convertToPrimaryWallet`): re-point `walletFk`, and convert `openingAmount` and `currentValue` when the currency differs. `convertToPrimaryWallet` ends by calling `deleteWallet`, so re-point before that call or the investments are deleted with the old account.
- **Bulk "move to account"** (`selectedTransactionsAppBar.dart`): skip linked transactions, since they must stay on the funding account.
- **First use:** call `initializeBalanceCorrectionCategory()` before creating a linked transaction, so category `"0"` exists.

## Net worth

Net worth is today the sum of paid transactions per account (`watchTotalWithCountOfWallet`). Add a stream that sums `currentValue` of non-archived investments, converted to the primary currency and filtered by the selected accounts, and combine it with that total in:

- `lib/pages/homePage/homePageNetWorth.dart`
- `lib/widgets/util/checkWidgetLaunch.dart` (Android home screen widgets)

Do not change `watchTotalWithCountOfWallet` itself; account balances use it and must stay cash only.

When the net worth period is not "all time", show cash flow only, as today, because no past values are stored.

## Screens

- **Investments page**, reached from the existing navigation options: total value, total gain, a row per investment, archived ones collapsed.
- **Add or edit investment:** name, type, account, opening amount, current value, note.
- **Investment detail:** invested, value, gain and percentage, value date, linked transactions, and the actions invest, withdraw and update value.
- **Transaction rows** with `investmentFk` show the investment's name.

New strings go through the existing translation files.

## Changes by area

| Area | Change |
|---|---|
| `lib/database/tables.dart` | Table, column, `schemaVersionGlobal = 47`, `from46To47`, queries, delete logs |
| Generated code | `tables.g.dart`, `schema_versions.dart`, `drift_schemas/drift_schema_v47.json` |
| Sync, `tables.dart` | Append `Investment` to `DeleteLogType` and `UpdateLogType` **after** `Unused` (stored as integers); handle both in `processSyncLogs`; add `getAllNewInvestments` |
| Sync, `lib/struct/syncClient.dart` | Collect new investments |
| `lib/pages/addTransactionPage.dart` | `createTransaction()` builds a new `Transaction`, so it must copy `investmentFk` or every edit drops the link. Lock category and account on linked transactions |
| Transfer pairing | `getCloselyRelatedBalanceCorrectionTransaction` matches category `"0"` rows by time. Exclude rows with `investmentFk` |

Database backup and restore copy the whole file, so they need no change. CSV export will not carry the link.

## Risks

1. **Totals that include balance corrections.** Queries called with `isIncome == null` include category `"0"`. A transfer cancels out there, but a single investment transaction does not, so it appears as net outflow. Check each net total (all-spending summary, account details, budgets, goals) during implementation. Investing is real cash leaving the account, so showing it in net cash flow is intended; showing it as spending or against a budget is a bug.
2. **Mixed app versions.** An older app that syncs does not know `investmentFk`. If it edits a linked transaction, the synced row can replace the newer one and clear the link. Also, once an investment has been deleted, its delete log has a type the older app does not know, so its sync is likely to fail until it is updated. Update all devices together, and say so in the release notes.
3. **Upstream merges.** If upstream Cashew ships its own schema 47, the migrations collide and must be renumbered by hand. Existing users of this fork would need a migration that handles both.

## Tests

- Migration 46 → 47 keeps all existing rows.
- Invest, withdraw and delete give the expected invested, value, gain and net worth, including a second currency.
- Income, expense and budget totals are unchanged by investing.
- Editing a linked transaction keeps `investmentFk`.
- Sync carries create, update and delete between two databases.

## Build order

1. Schema, migration, queries, tests.
2. Sync and delete handling.
3. Investments screens and the transaction edit changes.
4. Net worth and the home screen widgets.

Release only when all four are done.

## Open questions

1. Is it acceptable that investing lowers the account's net cash flow, while never counting as an expense?
2. Should money come only from one funding account per investment?
3. Which country are the investments in? It does not block phase 1, but decides the price source and deposit compounding later.

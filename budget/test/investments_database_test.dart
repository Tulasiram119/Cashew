import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:budget/database/tables.dart';
import 'package:budget/widgets/periodCyclePicker.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/struct/syncClient.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:drift_dev/api/migrations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/open.dart';

import 'generated_schema/schema.dart';

Investment investment({double openingAmount = 0, bool archived = false}) =>
    Investment(
      investmentPk: "fund",
      name: " Index fund ",
      type: InvestmentType.mutualFund,
      walletFk: "0",
      openingAmount: openingAmount,
      currentValue: 1200,
      valueDate: DateTime(2026, 1, 1),
      note: "",
      archived: archived,
      order: 0,
      dateCreated: DateTime(2026, 1, 1),
    );

TransactionsCompanion movement(double amount,
        {String? investmentFk = "fund", bool paid = true}) =>
    TransactionsCompanion.insert(
      name: "",
      amount: amount,
      note: "",
      categoryFk: "0",
      paid: Value(paid),
      investmentFk: Value(investmentFk),
      dateTimeModified: Value(DateTime(2020)),
    );

TransactionWallet wallet(String pk, int order, String currency) =>
    TransactionWallet(
      walletPk: pk,
      name: pk,
      dateCreated: DateTime(2026, 1, 1),
      order: order,
      currency: currency,
      decimals: 2,
    );

// What another device would pick up from this one
Future<List<SyncLog>> changesSince(
    FinanceDatabase from, DateTime lastSynced) async {
  return [
    for (Investment entry in await from.getAllNewInvestments(lastSynced))
      SyncLog(
        deleteLogType: null,
        updateLogType: UpdateLogType.Investment,
        pk: entry.investmentPk,
        itemToUpdate: entry,
        transactionDateTime: entry.dateTimeModified,
      ),
    for (Transaction entry in await from.getAllNewTransactions(lastSynced))
      SyncLog(
        deleteLogType: null,
        updateLogType: UpdateLogType.Transaction,
        pk: entry.transactionPk,
        itemToUpdate: entry,
        transactionDateTime: entry.dateTimeModified,
      ),
    for (DeleteLog entry in await from.getAllNewDeleteLogs(lastSynced))
      SyncLog(
        deleteLogType: entry.type,
        updateLogType: null,
        pk: entry.entryPk,
        transactionDateTime: entry.dateTimeModified,
      ),
  ];
}

void main() {
  setUpAll(() {
    // Some Linux machines only have the versioned library name
    if (Platform.isLinux) {
      open.overrideFor(OperatingSystem.linux, () {
        try {
          return DynamicLibrary.open("libsqlite3.so");
        } catch (e) {
          return DynamicLibrary.open("libsqlite3.so.0");
        }
      });
    }
  });

  group('investment queries', () {
    late FinanceDatabase db;

    setUp(() => db = FinanceDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    test('saves and lists investments, hiding archived ones', () async {
      await db.createOrUpdateInvestment(investment());
      expect((await db.getInvestmentInstance("fund")).name, "Index fund");
      expect(await db.watchAllInvestments().first, hasLength(1));

      await db.createOrUpdateInvestment(investment(archived: true));
      expect(await db.watchAllInvestments().first, isEmpty);
      expect(await db.watchAllInvestments(includeArchived: true).first,
          hasLength(1));
    });

    test('invested amount is the opening amount when nothing is linked',
        () async {
      await db.createOrUpdateInvestment(investment(openingAmount: 500));
      expect(await db.watchInvestedAmount("fund").first, 500);
    });

    test('invested amount counts paid linked money in and out', () async {
      await db.createOrUpdateInvestment(investment(openingAmount: 500));
      await db.into(db.transactions).insert(movement(-1000));
      await db.into(db.transactions).insert(movement(400));
      await db.into(db.transactions).insert(movement(-50, paid: false));
      await db.into(db.transactions).insert(movement(-70, investmentFk: null));

      expect(await db.watchInvestedAmount("fund").first, 1100);
    });
  });

  group('investment delete and sync', () {
    late FinanceDatabase db;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      sharedPreferences = await SharedPreferences.getInstance();
      appStateSettings = {
        "selectedWalletPk": "0",
        "sharedBudgets": false,
        "cachedCurrencyExchange": {"usd": 1, "inr": 80},
        "customCurrencyAmounts": {},
      };
      db = FinanceDatabase(NativeDatabase.memory());
      database = db;
      await db.createOrUpdateWallet(wallet("0", 0, "usd"));
      await db.createOrUpdateWallet(wallet("second", 1, "inr"));
      await db.createOrUpdateInvestment(investment(openingAmount: 500));
      await db.into(db.transactions).insert(movement(-1000));
    });
    tearDown(() => db.close());

    Future<List<Transaction>> transactions() =>
        db.select(db.transactions).get();
    Future<List<Investment>> investments() =>
        db.watchAllInvestments(includeArchived: true).first;

    test('deleting an investment can keep its transactions', () async {
      await db.deleteInvestment("fund", deleteLinkedTransactions: false);

      expect(await investments(), isEmpty);
      expect((await transactions()).single.investmentFk, isNull);
      expect(
          (await db.getAllDeleteLogs()).single.type, DeleteLogType.Investment);
    });

    test('deleting an investment can delete its transactions', () async {
      await db.deleteInvestment("fund", deleteLinkedTransactions: true);

      expect(await investments(), isEmpty);
      expect(await transactions(), isEmpty);
    });

    test('deleting the funding account deletes its investments', () async {
      await db
          .createOrUpdateInvestment(investment().copyWith(walletFk: "second"));
      await db.deleteWallet("second", 1);

      expect(await investments(), isEmpty);
      expect((await db.getAllDeleteLogs()).map((log) => log.type),
          contains(DeleteLogType.Investment));
    });

    test('merging accounts moves and converts investments', () async {
      final allWallets = AllWallets(
        list: await db.getAllWallets(),
        indexedByPk: {
          for (var w in await db.getAllWallets()) w.walletPk: w,
        },
      );
      await db.moveWalletTransactions(allWallets, "0", "second");

      final Investment moved = (await investments()).single;
      expect(moved.walletFk, "second");
      expect(moved.openingAmount, 40000);
      expect(moved.currentValue, 96000);
      expect((await transactions()).single.investmentFk, "fund");
    });

    test('moving selected transactions leaves linked ones in place', () async {
      final allWallets = AllWallets(list: [], indexedByPk: {});
      await db.moveWalletTransactions(allWallets, null, "second",
          transactionsToMove: await transactions());

      expect((await transactions()).single.walletFk, "0");
      expect((await investments()).single.walletFk, "0");
    });

    test('replacing the primary account keeps the investments', () async {
      await db
          .createOrUpdateInvestment(investment().copyWith(walletFk: "second"));
      await db.convertToPrimaryWallet(wallet("second", 1, "inr"));

      expect((await investments()).single.walletFk, "0");
    });

    test('investing and withdrawing adjust the value and the account',
        () async {
      await db.changeInvestmentAmount("fund", 300);
      await db.changeInvestmentAmount("fund", -100);

      final InvestmentWithInvested item =
          (await db.watchInvestmentsWithInvested().first).single;
      expect(item.investment.currentValue, 1400);
      expect(item.invested, 1700);
      expect(item.gain, -300);
      final added = (await transactions())
          .where((t) => t.amount != -1000 && t.investmentFk == "fund");
      expect(added.map((t) => t.amount).toList()..sort(), [-300, 100]);
      expect(added.every((t) => t.categoryFk == "0" && t.paid), isTrue);

      await db.changeInvestmentAmount("fund", -5000);
      expect((await db.getInvestmentInstance("fund")).currentValue, 0);
    });

    test('investment transactions are never paired or recategorised', () async {
      await db.changeInvestmentAmount("fund", 300);
      await db.into(db.transactions).insert(movement(300, investmentFk: null));
      final linked =
          (await transactions()).where((t) => t.investmentFk != null).toList();

      expect(
          await db.getCloselyRelatedBalanceCorrectionTransaction(linked.first),
          isNull);

      await db.moveTransactionsToCategory(linked, "1", null, true);
      expect(
          (await transactions())
              .where((t) => t.investmentFk != null)
              .every((t) => t.categoryFk == "0"),
          isTrue);
    });

    test('net worth is account balances plus active investments', () async {
      final allWallets = AllWallets(
        list: await db.getAllWallets(),
        indexedByPk: {
          for (var w in await db.getAllWallets()) w.walletPk: w,
        },
      );
      // 1200 in the fund, 1000 taken out of the usd account
      final values = StreamIterator(db.watchNetWorth(allWallets: allWallets));
      addTearDown(values.cancel);
      Future<double> next() async {
        expect(await values.moveNext(), isTrue);
        return values.current!.total;
      }

      expect(await next(), 200);

      // Changing only an investment still updates the total
      await db.createOrUpdateInvestment(
          investment().copyWith(currentValue: 1500));
      expect(await next(), 500);

      expect(
          (await db
                  .watchNetWorth(allWallets: allWallets, walletPks: ["second"])
                  .first)!
              .total,
          0);

      // An 80 to 1 account is converted to the primary currency
      await db.createOrUpdateInvestment(
          investment().copyWith(walletFk: "second", currentValue: 800));
      expect(
          (await db
                  .watchNetWorth(allWallets: allWallets, walletPks: ["second"])
                  .first)!
              .total,
          10);

      await db.createOrUpdateInvestment(investment(archived: true));
      expect((await db.watchNetWorth(allWallets: allWallets).first)!.total,
          -1000);
    });

    test('net worth for a period shows only its transactions', () async {
      appStateSettings["selectedPeriodCycleTypeNetWorth"] =
          CycleType.pastDays.index;
      appStateSettings["customPeriodPastDaysNetWorth"] = 30;
      final allWallets = AllWallets(
        list: await db.getAllWallets(),
        indexedByPk: {
          for (var w in await db.getAllWallets()) w.walletPk: w,
        },
      );

      expect((await db.watchNetWorth(allWallets: allWallets).first)!.total,
          -1000);
    });

    test('sync carries creation, updates and deletion', () async {
      final other = FinanceDatabase(NativeDatabase.memory());
      addTearDown(other.close);
      final DateTime start = DateTime(2000);

      await other.processSyncLogs(await changesSince(db, start));
      expect((await other.getInvestmentInstance("fund")).openingAmount, 500);
      expect((await other.select(other.transactions).getSingle()).investmentFk,
          "fund");

      await db.createOrUpdateInvestment(
          investment().copyWith(currentValue: 1500),
          customDateTimeModified:
              DateTime.now().add(const Duration(seconds: 5)));
      await other.processSyncLogs(await changesSince(db, start));
      expect((await other.getInvestmentInstance("fund")).currentValue, 1500);

      // Delete logs only remove rows older than the deletion
      await db.createOrUpdateInvestment(investment(),
          customDateTimeModified: DateTime(2020));
      await other.createOrUpdateInvestment(investment(),
          customDateTimeModified: DateTime(2020));
      await db.deleteInvestment("fund", deleteLinkedTransactions: true);
      await other.processSyncLogs(await changesSince(db, start));
      expect(await other.watchAllInvestments().first, isEmpty);
      expect(await other.select(other.transactions).get(), isEmpty);
    });
  });

  test('upgrading from schema 46 keeps transactions and adds investments',
      () async {
    final verifier = SchemaVerifier(GeneratedHelper());
    final schema = await verifier.schemaAt(46);
    schema.rawDatabase.execute(
        "INSERT INTO transactions (transaction_pk, name, amount, note, "
        "category_fk, wallet_fk, date_created, income, paid, skip_paid) "
        "VALUES ('old', 'Coffee', -3.5, '', '1', '0', 0, 0, 1, 0)");

    final db = FinanceDatabase(schema.newConnection());
    addTearDown(db.close);

    final Transaction old = await db.select(db.transactions).getSingle();
    expect(old.name, "Coffee");
    expect(old.amount, -3.5);
    expect(old.investmentFk, isNull);

    await db.createOrUpdateInvestment(investment());
    expect(await db.watchAllInvestments().first, hasLength(1));
  });
}

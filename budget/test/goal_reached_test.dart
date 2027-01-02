import 'dart:ffi';
import 'dart:io';

import 'package:budget/database/tables.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/struct/upcomingTransactionsFunctions.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/open.dart';

TransactionWallet wallet(String pk, int order, String currency) =>
    TransactionWallet(
      walletPk: pk,
      name: pk,
      dateCreated: DateTime(2026, 1, 1),
      order: order,
      currency: currency,
      decimals: 2,
    );

Objective goal({bool income = true, String walletFk = "0"}) => Objective(
      objectivePk: "goal",
      type: ObjectiveType.goal,
      name: "Trip",
      amount: 100,
      order: 0,
      dateCreated: DateTime(2026, 1, 1),
      income: income,
      pinned: false,
      archived: false,
      walletFk: walletFk,
    );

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

  late FinanceDatabase db;
  // The primary currency is inr, 80 to 1 usd
  final AllWallets allWallets = AllWallets(
    list: [wallet("0", 0, "inr"), wallet("usd", 1, "usd")],
    indexedByPk: {
      "0": wallet("0", 0, "inr"),
      "usd": wallet("usd", 1, "usd"),
    },
  );

  setUp(() {
    appStateSettings = {
      "selectedWalletPk": "0",
      "cachedCurrencyExchange": {"usd": 1, "inr": 80},
      "customCurrencyAmounts": {},
    };
    db = FinanceDatabase(NativeDatabase.memory());
    database = db;
  });
  tearDown(() => db.close());

  Future<void> add(double amount, {bool paid = true, String walletFk = "0"}) =>
      db.into(db.transactions).insert(TransactionsCompanion.insert(
            name: "",
            amount: amount,
            note: "",
            categoryFk: "1",
            walletFk: Value(walletFk),
            paid: Value(paid),
            objectiveFk: Value("goal"),
          ));

  test('the total of a goal counts its paid transactions', () async {
    await add(60);
    await add(40, paid: false);
    expect(
        await db.getTotalTowardsObjective(
            allWallets, "goal", ObjectiveType.goal),
        60);
  });

  for (bool income in [true, false]) {
    final int sign = income ? 1 : -1;
    test('a ${income ? "savings" : "spending"} goal is reached at its amount',
        () async {
      expect(await isGoalReached(allWallets, goal(income: income)), false);
      await add(60.0 * sign);
      expect(await isGoalReached(allWallets, goal(income: income)), false);
      await add(40.0 * sign);
      expect(await isGoalReached(allWallets, goal(income: income)), true);
      await add(10.0 * sign);
      expect(await isGoalReached(allWallets, goal(income: income)), true);
    });
  }

  test('a goal in another currency is compared in the same currency',
      () async {
    final Objective usdGoal = goal(walletFk: "usd");
    await add(50, walletFk: "usd");
    expect(await isGoalReached(allWallets, usdGoal), false);
    await add(50, walletFk: "usd");
    expect(await isGoalReached(allWallets, usdGoal), true);
  });
}

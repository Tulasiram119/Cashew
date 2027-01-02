import 'dart:ffi';
import 'dart:io';

import 'package:budget/database/tables.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/struct/upcomingTransactionsFunctions.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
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

Objective loanObjective({required bool lent, required bool archived}) =>
    Objective(
      objectivePk: "-1",
      type: ObjectiveType.loan,
      name: "Ravi",
      amount: 0,
      order: 0,
      dateCreated: DateTime(2026, 3, 1),
      income: lent,
      pinned: false,
      archived: archived,
      walletFk: "0",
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
  final AllWallets allWallets = AllWallets(
    list: [wallet("0", 0, "usd"), wallet("second", 1, "inr")],
    indexedByPk: {
      "0": wallet("0", 0, "usd"),
      "second": wallet("second", 1, "inr"),
    },
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    sharedPreferences = await SharedPreferences.getInstance();
    appStateSettings = {
      "selectedWalletPk": "0",
      "sharedBudgets": false,
      "longTermLoansDifferenceFeature": false,
      "cachedCurrencyExchange": {"usd": 1, "inr": 80},
      "customCurrencyAmounts": {},
    };
    db = FinanceDatabase(NativeDatabase.memory());
    database = db;
    await db.createOrUpdateWallet(wallet("0", 0, "usd"));
    await db.createOrUpdateWallet(wallet("second", 1, "inr"));
    await db.createOrUpdateCategory(TransactionCategory(
      categoryPk: "1",
      name: "Friends",
      dateCreated: DateTime(2026, 1, 1),
      order: 0,
      income: false,
    ));
  });
  tearDown(() => db.close());

  Future<List<Transaction>> transactions() => db.select(db.transactions).get();
  Future<List<Objective>> objectives() => db.select(db.objectives).get();

  Future<double> balance(String walletPk, {DateTime? before}) async {
    double total = 0;
    for (Transaction t in await transactions()) {
      if (t.paid &&
          t.walletFk == walletPk &&
          (before == null || t.dateCreated.isBefore(before))) total += t.amount;
    }
    return total;
  }

  Future<Transaction> addLoan({required bool lent}) async {
    await db.createOrUpdateTransaction(
      Transaction(
        transactionPk: "loan",
        name: "Ravi",
        amount: 2000,
        note: "",
        categoryFk: "1",
        walletFk: "0",
        dateCreated: DateTime(2026, 3, 1),
        income: !lent,
        paid: true,
        skipPaid: false,
        type:
            lent ? TransactionSpecialType.credit : TransactionSpecialType.debt,
      ),
    );
    return db.getTransactionFromPk("loan");
  }

  Future<LoanRepayment> repay(
    Transaction loan, {
    double amount = 2000,
    String walletFk = "0",
    bool inFull = true,
  }) =>
      db.repayOneTimeLoan(
        loan,
        objective: loanObjective(lent: !loan.income, archived: inFull),
        initialRecordName: "Initial Record",
        amount: amount,
        walletFk: walletFk,
        date: DateTime(2026, 6, 1),
      );

  for (bool lent in [true, false]) {
    final String kind = lent ? "lent" : "borrowed";
    final double loanAmount = lent ? -2000 : 2000;

    test('repaying $kind money in full keeps the history', () async {
      await repay(await addLoan(lent: lent));

      expect(await balance("0", before: DateTime(2026, 5, 1)), loanAmount);
      expect(await balance("0"), 0);

      final Objective loan = (await objectives()).single;
      expect(loan.archived, true);
      expect(await db.watchTotalAmountObjectiveLoan(allWallets, loan).first,
          loanAmount);
      expect(await db.watchTotalTowardsObjective(allWallets, loan).first, 0);
      for (Transaction t in await transactions()) {
        expect(t.type, null);
        expect(t.objectiveLoanFk, loan.objectivePk);
      }
    });

    test('a partial repayment of $kind money leaves the rest open', () async {
      await repay(await addLoan(lent: lent), amount: 500, inFull: false);

      expect(await balance("0"), loanAmount * 0.75);
      expect((await objectives()).single.archived, false);
    });

    test('undoing a repayment of $kind money restores the loan', () async {
      final Transaction original = await addLoan(lent: lent);
      await db.undoLoanRepayment(await repay(original));

      expect(await objectives(), isEmpty);
      final Transaction restored = (await transactions()).single;
      expect(
          restored.copyWith(
              dateTimeModified: Value(original.dateTimeModified)),
          original);
      expect(await balance("0"), loanAmount);
    });
  }

  group('a long term loan is repaid', () {
    Future<Objective> addLongTermLoan(
        {required bool lent, double amount = 0, String walletFk = "0"}) async {
      final Objective loan = loanObjective(lent: lent, archived: false)
          .copyWith(objectivePk: "long", amount: amount, walletFk: walletFk);
      await db.into(db.objectives).insert(loan);
      return loan;
    }

    Future<void> record(double amount,
            {bool paid = true, String walletFk = "0"}) =>
        db.into(db.transactions).insert(TransactionsCompanion.insert(
              name: "",
              amount: amount,
              note: "",
              categoryFk: "1",
              walletFk: Value(walletFk),
              income: Value(amount > 0),
              paid: Value(paid),
              objectiveLoanFk: Value("long"),
            ));

    for (bool lent in [true, false]) {
      final int sign = lent ? 1 : -1;
      test('when all ${lent ? "lent" : "borrowed"} money is returned',
          () async {
        final Objective loan = await addLongTermLoan(lent: lent);
        await record(-0.3 * sign);
        expect(await isLoanRepaid(allWallets, loan), false);
        await record(0.1 * sign);
        await record(0.1 * sign);
        await record(0.1 * sign, paid: false);
        expect(await isLoanRepaid(allWallets, loan), false);
        await record(0.1 * sign);
        expect(await isLoanRepaid(allWallets, loan), true);
        // Lending or borrowing more opens it again
        await record(-5.0 * sign);
        expect(await isLoanRepaid(allWallets, loan), false);
      });

      test(
          'when a ${lent ? "lent" : "borrowed"} amount set on the loan is '
          'returned in another currency', () async {
        final Objective loan =
            await addLongTermLoan(lent: lent, amount: 8000, walletFk: "second");
        await record(60.0 * sign);
        expect(await isLoanRepaid(allWallets, loan), false);
        await record(40.0 * sign);
        expect(await isLoanRepaid(allWallets, loan), true);
      });
    }

    test('but not when nothing was lent yet', () async {
      final Objective loan = await addLongTermLoan(lent: true);
      await record(10);
      expect(await isLoanRepaid(allWallets, loan), false);
    });

    test('but not when it only tracks the difference', () async {
      appStateSettings["longTermLoansDifferenceFeature"] = true;
      final Objective loan = await addLongTermLoan(lent: true, amount: -1);
      await record(-10);
      await record(10);
      expect(await isLoanRepaid(allWallets, loan), false);
    });
  });

  test('a repayment can go to an account with another currency', () async {
    await repay(await addLoan(lent: true),
        amount: 2000 * 80, walletFk: "second");

    expect(await balance("0"), -2000);
    expect(await balance("second"), 160000);
    final Objective loan = (await objectives()).single;
    expect(await db.watchTotalTowardsObjective(allWallets, loan).first,
        closeTo(0, 0.0001));
  });

  test('a repayment that cannot be saved leaves the loan as it was', () async {
    final Transaction loan = await addLoan(lent: true);
    await expectLater(repay(loan, amount: double.nan), throwsA(anything));

    expect(await objectives(), isEmpty);
    expect((await transactions()).single, loan);
  });
}

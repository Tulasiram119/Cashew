import 'dart:ffi';
import 'dart:io';

import 'package:budget/database/tables.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/fundPrices.dart';
import 'package:budget/struct/settings.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:drift_dev/api/migrations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/open.dart';

import 'generated_schema/schema.dart';

const String header =
    "Scheme Code;ISIN Div Payout/ ISIN Growth;ISIN Div Reinvestment;"
    "Scheme Name;Plan;Option;Net Asset Value;Date";

String priceFile(String nav) => [
      header,
      "",
      "Open Ended Schemes(Equity)",
      "Axis Mutual Fund",
      "135762;INF846K01WO1;-;Axis Children's Fund;Direct Plan;Growth Option;$nav;24-Dec-2026",
      "148085;INF789F1AOW2;-;UTI Bond Fund;;;6.8146;27-Jan-2022",
      "1;-;-;Closed Fund;;;0.0000;24-Dec-2026",
      "2;-;-;Broken Fund;;;N.A.;24-Dec-2026",
    ].join("\r\n");

Investment fund({
  double openingUnits = 100,
  String walletFk = "0",
  String? priceCode = "135762",
}) =>
    Investment(
      investmentPk: "fund",
      name: "Fund",
      type: InvestmentType.mutualFund,
      walletFk: walletFk,
      openingAmount: 1000,
      openingUnits: openingUnits,
      priceCode: priceCode,
      currentValue: 700,
      valueDate: DateTime(2026, 1, 1),
      note: "",
      archived: false,
      order: 0,
      dateCreated: DateTime(2026, 1, 1),
    );

void main() {
  setUpAll(() {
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

  group("price file", () {
    test("reads rows, skipping headings and unusable prices", () {
      final prices = parseFundPrices(priceFile("31.4089"));
      expect(prices.map((p) => p.code), ["135762", "148085"]);
      expect(prices.first.name,
          "Axis Children's Fund - Direct Plan - Growth Option");
      expect(prices.first.price, 31.4089);
      expect(prices.first.date, DateTime(2026, 12, 24));
      expect(prices.last.name, "UTI Bond Fund");
    });

    test("search needs every word and puts names starting with it first", () {
      FundPrice fund(String scheme) => FundPrice(
          code: scheme,
          scheme: scheme,
          variant: "Direct Plan - Growth",
          price: 1,
          date: DateTime(2026));
      final funds = [fund("Big Axis Fund"), fund("Axis Bond"), fund("UTI")];
      List<String> search(String text) =>
          searchFunds(funds, text).map((f) => f.scheme).toList();
      expect(search("axis"), ["Axis Bond", "Big Axis Fund"]);
      expect(search(" direct  AXIS bond "), ["Axis Bond"]);
      expect(search("  "), isEmpty);
    });

    test("is rejected when a column is missing", () {
      expect(() => parseFundPrices("Scheme Code;Scheme Name;Date\n1;a;b"),
          throwsFormatException);
      expect(() => parseFundPrices(""), throwsFormatException);
    });
  });

  group("priced funds", () {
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
      await db.createOrUpdateWallet(TransactionWallet(
          walletPk: "0",
          name: "Bank",
          dateCreated: DateTime(2026),
          order: 0,
          currency: "inr",
          decimals: 2));
      await db.createOrUpdateInvestment(fund());
    });
    tearDown(() => db.close());

    Future<InvestmentWithInvested> item() =>
        db.getInvestmentWithInvested("fund");
    Future<void> price(double value) =>
        db.createOrUpdateSecurityPrice(SecurityPrice(
            priceCode: "135762",
            name: "Fund",
            price: value,
            priceDate: DateTime(2026, 12, 24)));

    test("keep the entered value until a price arrives", () async {
      expect((await item()).value, 700);
      await price(20);
      expect((await item()).value, 2000);
    });

    test("value follows units bought, sold, edited and deleted", () async {
      await price(20);
      await db.changeInvestmentAmount("fund", 500, units: 25);
      await db.changeInvestmentAmount("fund", -100, units: 5);

      InvestmentWithInvested now = await item();
      expect(now.units, 120);
      expect(now.value, 2400);
      expect(now.invested, 1400);
      expect(now.gain, 1000);
      // The entered value is not adjusted for priced funds
      expect(now.investment.currentValue, 700);

      final bought = (await db.select(db.transactions).get())
          .firstWhere((t) => t.amount < 0);
      await db.createOrUpdateTransaction(
          bought.copyWith(investmentUnits: const Value(30)));
      expect((await item()).units, 125);

      await db.deleteTransaction(bought.transactionPk);
      expect((await item()).units, 95);
    });

    test("value is converted to the account currency", () async {
      await db.createOrUpdateWallet(TransactionWallet(
          walletPk: "usd",
          name: "Dollars",
          dateCreated: DateTime(2026),
          order: 1,
          currency: "usd",
          decimals: 2));
      await db.createOrUpdateInvestment(fund(walletFk: "usd"));
      await price(20);
      expect((await item()).value, 25);
    });

    test("net worth follows a new price", () async {
      final wallets = await db.getAllWallets();
      final totals = db.watchTotalOfInvestments(
          allWallets: AllWallets(
              list: wallets,
              indexedByPk: {for (var w in wallets) w.walletPk: w}));
      final expectation = expectLater(totals, emitsInOrder([700, 2000]));
      await Future.delayed(const Duration(milliseconds: 50));
      await price(20);
      await expectation;
    });

    test("refresh saves held funds only, and is throttled", () async {
      int requests = 0;
      String nav = "20";
      bool fail = false;
      final client = MockClient((request) async {
        requests++;
        return fail
            ? http.Response("", 500)
            : http.Response(priceFile(nav), 200);
      });

      expect(await refreshFundPrices(client: client, force: true), isTrue);
      expect((await item()).value, 2000);
      expect(await db.select(db.securityPrices).get(), hasLength(1));

      nav = "30";
      expect(await refreshFundPrices(client: client), isTrue);
      expect(requests, 1);

      fail = true;
      expect(await refreshFundPrices(client: client, force: true), isFalse);
      expect((await item()).value, 2000);
    });

    test("nothing is downloaded without a priced fund", () async {
      await db.createOrUpdateInvestment(fund(priceCode: null));
      final client = MockClient((request) async => fail("downloaded"));
      expect(await refreshFundPrices(client: client, force: true), isTrue);
    });
  });

  test("upgrading from schema 47 keeps investments", () async {
    final schema = await SchemaVerifier(GeneratedHelper()).schemaAt(47);
    schema.rawDatabase.execute(
        'INSERT INTO investments (investment_pk, name, type, wallet_fk, '
        'opening_amount, current_value, value_date, note, archived, "order", '
        "date_created) VALUES ('old', 'Old fund', 0, '0', 10, 20, 0, '', 0, 0, 0)");

    final db = FinanceDatabase(schema.newConnection());
    addTearDown(db.close);

    final Investment old = await db.getInvestmentInstance("old");
    expect(old.currentValue, 20);
    expect(old.openingUnits, 0);
    expect(old.priceCode, isNull);
    expect(await db.select(db.securityPrices).get(), isEmpty);
  });
}

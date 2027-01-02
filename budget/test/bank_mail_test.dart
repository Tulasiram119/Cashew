import 'dart:ffi';
import 'dart:io';

import 'package:budget/database/tables.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/messageTransactionService.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/struct/transactionMessageParser.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notification_listener_service/notification_event.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/open.dart';

const String airtelMail = '''
Dear Customer,

This is to inform you that ₹*80.00 was debited from your Airtel Payments Bank account XXXXXX3341 on 02-Jan-2027.

Transaction ID: PH701020901002104

If you have any queries or did not authorise this transaction, please raise a ticket with our helpdesk.

Thank you for banking with us.

Contact Us:
📞 1800 234 00
📧 wecare@airtel.bank.in

Warm Regards,
Airtel Payments Bank''';

final DateTime sentAt = DateTime(2027, 1, 2, 9, 1);

ServiceNotificationEvent gmail({
  String sender = "Airtel Payments Bank",
  String text = airtelMail,
  String id = "mail_1",
  DateTime? time,
  bool isGroupSummary = false,
}) =>
    ServiceNotificationEvent(
      packageName: "com.google.android.gm",
      hasRemoved: false,
      title: sender,
      content: "Transaction alert",
      fullContent: "Transaction alert\n$text",
      timestamp: (time ?? sentAt).millisecondsSinceEpoch,
      captureId: id,
      isGroupSummary: isGroupSummary,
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

  group('parsing', () {
    test('reads an Airtel Payments Bank mail', () {
      final parsed = TransactionMessageParser.parse(airtelMail)!;
      expect(parsed.amount, 80);
      expect(parsed.isIncome, false);
      expect(parsed.currencyCode, "INR");
      expect(parsed.accountLast4, "3341");
      expect(parsed.referenceId, "PH701020901002104");
      expect(parsed.title, "Bank Debit");
    });

    test('reads the reference number from a sentence', () {
      final parsed = TransactionMessageParser.parse(
          "Rs.150.00 has been debited from account 1234 to VPA chai@ybl on "
          "22-12-26. Your UPI transaction reference number is 635123456789.")!;
      expect(parsed.referenceId, "635123456789");
    });

    test('a word is never read as the reference', () {
      final parsed = TransactionMessageParser.parse(
          "Rs.150 debited from account 1234. UPI transaction completed.")!;
      expect(parsed.referenceId, null);
    });

    test('a footer about OTPs does not hide the transaction', () {
      const String text = "Rs.150 was debited from account 1234. "
          "Never share your OTP or CVV with anyone.";
      expect(TransactionMessageParser.parse(text), null);
      expect(
          TransactionMessageParser.parse(
                  TransactionMessageParser.removeMailFooter(text))!
              .amount,
          150);
    });

    test('tells banks from other senders', () {
      for (String bank in ["HDFC Bank InstaAlerts", "alerts@axisbank.com"])
        expect(TransactionMessageParser.isBankSender(bank), true);
      expect(TransactionMessageParser.isBankSender("Swiggy"), false);
      expect(
          TransactionMessageParser.isBankSender("My Credit Union",
              extraSenders: "fi, credit union"),
          true);
    });
  });

  group('Gmail notifications', () {
    late FinanceDatabase db;
    List<PendingMessageTransaction> pending() =>
        MessageTransactionService.pendingTransactionsNotifier.value;

    int testNumber = 0;
    // Handled messages are remembered, so each test has its own day
    late DateTime time;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      sharedPreferences = await SharedPreferences.getInstance();
      appStateSettings = {"selectedWalletPk": "0", "mailBankSenders": ""};
      db = FinanceDatabase(NativeDatabase.memory());
      database = db;
      MessageTransactionService.pendingTransactionsNotifier.value = [];
      MessageTransactionService.addedTransactionsNotifier.value = [];
      MessageTransactionService.dismissedTransactionsNotifier.value = [];
      time = sentAt.add(Duration(days: ++testNumber));
    });
    tearDown(() => db.close());

    Future<void> receive(ServiceNotificationEvent event) =>
        MessageTransactionService.processNotificationEvent(event);

    // Without the reference, as when the notification is cut off
    final String cutOff = airtelMail.split("Transaction ID").first;

    test('a bank mail is queued once with the time it was sent', () async {
      await receive(gmail(id: "a", time: time));
      await receive(gmail(id: "a", time: time));
      expect(pending().single.amount, 80);
      expect(pending().single.source, "mail");
      expect(pending().single.date, time);
    });

    test('summaries and other senders are ignored', () async {
      await receive(
          gmail(id: "b", text: cutOff, time: time, isGroupSummary: true));
      await receive(gmail(
          id: "c",
          sender: "Swiggy",
          text: "Total paid Rs 349 for your order",
          time: time));
      expect(pending(), isEmpty);
    });

    test('a sender added by the user is read', () async {
      appStateSettings["mailBankSenders"] = "Credit Union";
      await receive(gmail(
          id: "d", sender: "My Credit Union", text: cutOff, time: time));
      expect(pending(), hasLength(1));
    });

    test('equal payments at different times are both kept', () async {
      await receive(gmail(id: "e", text: cutOff, time: time));
      await receive(gmail(
          id: "f", text: cutOff, time: time.add(Duration(minutes: 5))));
      expect(pending(), hasLength(2));
    });

    for (bool smsFirst in [true, false]) {
      test('an SMS ${smsFirst ? "before" : "after"} the mail is not added twice',
          () async {
        Future<void> sms() => MessageTransactionService.processIncomingMessage(
              body: "Rs.80.00 debited from A/c XX3341 on 02-01-27. "
                  "UPI Ref 635123456789",
              timestamp: time.add(Duration(minutes: 1)),
              source: "sms",
            );
        if (smsFirst) await sms();
        await receive(gmail(id: "g$smsFirst", text: cutOff, time: time));
        if (!smsFirst) await sms();
        expect(pending(), hasLength(1));
      });
    }

    test('an SMS for another amount or account is kept', () async {
      await receive(gmail(id: "h", text: cutOff, time: time));
      for (String body in [
        "Rs.90.00 debited from A/c XX3341 on 02-01-27.",
        "Rs.80.00 debited from A/c XX9999 on 02-01-27.",
      ])
        await MessageTransactionService.processIncomingMessage(
            body: body, timestamp: time, source: "sms");
      expect(pending(), hasLength(3));
    });
  });
}

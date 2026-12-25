import 'dart:typed_data';

import 'package:budget/pages/autoTransactionsPageEmail.dart';
import 'package:budget/widgets/importDB.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('isSQLiteDatabase', () {
    test('accepts the SQLite header', () {
      expect(
        isSQLiteDatabase(Uint8List.fromList(
            [...'SQLite format 3'.codeUnits, 0, 16, 0])),
        isTrue,
      );
    });

    test('rejects other files', () {
      expect(isSQLiteDatabase(Uint8List(0)), isFalse);
      expect(
        isSQLiteDatabase(
            Uint8List.fromList('date,amount,note\n1,2,3'.codeUnits)),
        isFalse,
      );
    });
  });

  group('scanner templates', () {
    const String message = 'Paid Rs 250.00 at Cafe today';

    test('extract the text between the markers', () {
      expect(getTransactionAmountFromEmail(message, 'Rs ', ' at'), 250);
      expect(getTransactionTitleFromEmail(message, 'at ', ' today'), 'Cafe');
    });

    test('return nothing when the leading marker is absent', () {
      expect(getTransactionAmountFromEmail(message, 'INR ', ' at'), isNull);
      expect(getTransactionTitleFromEmail(message, 'from ', ' today'), isNull);
    });
  });
}

import '../lib/struct/transactionMessageParser.dart';

void expectEqual(Object? actual, Object? expected, String label) {
  if (actual != expected) {
    throw StateError('FAIL [$label]: expected <$expected>, got <$actual>');
  }
}

void expectTrue(bool condition, String label) {
  if (!condition) {
    throw StateError('FAIL [$label]: expected true, got false');
  }
}

void main() {
  int passed = 0;

  void test(String name, void Function() fn) {
    fn();
    passed++;
    print('PASS: $name');
  }

  final fixedTime = DateTime.utc(2026, 12, 22, 10, 0);

  test('HDFC UPI debit SMS', () {
    final res = TransactionMessageParser.parse(
      'Sent Rs.450.00 From HDFC Bank A/C *1234 To SWIGGY On 22/12/26 Ref 635123456789 Not You? Call 18002586161',
      sender: 'AD-HDFCBK',
      timestamp: fixedTime,
    );
    expectTrue(res != null, 'parsed');
    expectEqual(res!.amount, 450.0, 'amount');
    expectEqual(res.isIncome, false, 'isIncome');
    expectEqual(res.currencyCode, 'INR', 'currency');
    expectEqual(res.title, 'Swiggy', 'title');
    expectEqual(res.accountLast4, '1234', 'accountLast4');
    expectEqual(res.referenceId, '635123456789', 'ref');
  });

  test('ICICI UPI debit with merchant credited clause', () {
    final res = TransactionMessageParser.parse(
      'ICICI Bank Acct XX5678 debited for Rs 1,299.50 on 22-Dec-26; AMAZON PAY credited. UPI:635198765432. Call 18002662',
      sender: 'VM-ICICIB',
      timestamp: fixedTime,
    );
    expectTrue(res != null, 'parsed');
    expectEqual(res!.amount, 1299.5, 'amount');
    expectEqual(res.isIncome, false, 'isIncome should be debit not credit');
    expectEqual(res.accountLast4, '5678', 'accountLast4');
    expectEqual(res.referenceId, '635198765432', 'ref');
    expectEqual(res.title, 'Amazon Pay', 'title');
  });

  test('SBI UPI debit without currency symbol', () {
    final res = TransactionMessageParser.parse(
      'Dear UPI user A/C X9876 debited by 250.0 on date 22Dec26 trf to ZOMATO Refno 435678901234. If not u? call 1800111109',
      sender: 'JX-SBIUPI',
      timestamp: fixedTime,
    );
    expectTrue(res != null, 'parsed');
    expectEqual(res!.amount, 250.0, 'amount');
    expectEqual(res.isIncome, false, 'isIncome');
    expectEqual(res.accountLast4, '9876', 'accountLast4');
    expectEqual(res.title, 'Zomato', 'title');
    expectEqual(res.referenceId, '435678901234', 'ref');
  });

  test('Axis/Kotak IMPS credit ignores Avl Bal', () {
    final res = TransactionMessageParser.parse(
      'INR 50,000.00 credited to your A/c XX4321 on 22-12-2026 by IMPS from ACME CORP. Avl Bal INR 1,25,000.00.',
      sender: 'AX-AXISBK',
      timestamp: fixedTime,
    );
    expectTrue(res != null, 'parsed');
    expectEqual(res!.amount, 50000.0, 'amount should not be Avl Bal');
    expectEqual(res.isIncome, true, 'isIncome');
    expectEqual(res.currencyCode, 'INR', 'currency');
    expectEqual(res.accountLast4, '4321', 'accountLast4');
    expectEqual(res.title, 'Acme Corp', 'title');
  });

  test('Credit card spend ignores Avl Lmt', () {
    final res = TransactionMessageParser.parse(
      'Thank you for using your HDFC Bank Card ending 3456 for Rs. 1,499 at STARBUCKS on 22-12-2026. Avl Lmt: Rs. 80,000.',
      sender: 'AD-HDFCBK',
      timestamp: fixedTime,
    );
    expectTrue(res != null, 'parsed');
    expectEqual(res!.amount, 1499.0, 'amount');
    expectEqual(res.isIncome, false, 'isIncome');
    expectEqual(res.accountLast4, '3456', 'accountLast4');
    expectEqual(res.title, 'Starbucks', 'title');
  });

  test('Refund / cashback credit', () {
    final res = TransactionMessageParser.parse(
      'Rs 199.00 refunded to your Card ending 7890 from FlipKart.',
      timestamp: fixedTime,
    );
    expectTrue(res != null, 'parsed');
    expectEqual(res!.amount, 199.0, 'amount');
    expectEqual(res.isIncome, true, 'isIncome');
    expectEqual(res.accountLast4, '7890', 'accountLast4');
    expectEqual(res.title, 'Flipkart', 'title');
  });

  test('Google Pay / PhonePe notification', () {
    final paid = TransactionMessageParser.parse(
      'Paid ₹120 to Chai Point',
      source: 'notification',
      timestamp: fixedTime,
    );
    expectTrue(paid != null, 'paid parsed');
    expectEqual(paid!.amount, 120.0, 'paid amount');
    expectEqual(paid.isIncome, false, 'paid debit');
    expectEqual(paid.currencyCode, 'INR', 'paid currency');
    expectEqual(paid.title, 'Chai Point', 'paid title');

    final recv = TransactionMessageParser.parse(
      'Received ₹500 from Rahul Sharma',
      source: 'notification',
      timestamp: fixedTime,
    );
    expectTrue(recv != null, 'recv parsed');
    expectEqual(recv!.amount, 500.0, 'recv amount');
    expectEqual(recv.isIncome, true, 'recv credit');
    expectEqual(recv.title, 'Rahul Sharma', 'recv title');
  });

  test('International USD card spend', () {
    final res = TransactionMessageParser.parse(
      'You spent \$42.50 at UBER *TRIP on Dec 22.',
      timestamp: fixedTime,
    );
    expectTrue(res != null, 'parsed');
    expectEqual(res!.amount, 42.5, 'amount');
    expectEqual(res.isIncome, false, 'isIncome');
    expectEqual(res.currencyCode, 'USD', 'currency');
    expectEqual(res.title, 'Uber *trip', 'title');
  });

  test('UPI handle merchant cleanup', () {
    final res = TransactionMessageParser.parse(
      'Rs. 85.00 debited from A/c XX1122 to vpa swiggy@okaxis Ref 998877665544',
      timestamp: fixedTime,
    );
    expectTrue(res != null, 'parsed');
    expectEqual(res!.title, 'Swiggy', 'title');
    expectEqual(res.referenceId, '998877665544', 'ref');
  });

  test('Rejects OTP messages', () {
    final res = TransactionMessageParser.parse(
      '482910 is your OTP for transaction of Rs. 2,500.00 at AMAZON. Do not share with anyone.',
      timestamp: fixedTime,
    );
    expectEqual(res, null, 'OTP rejected');
  });

  test('Rejects failed / declined transactions', () {
    final res = TransactionMessageParser.parse(
      'Transaction of Rs. 500 at SWIGGY failed due to insufficient balance.',
      timestamp: fixedTime,
    );
    expectEqual(res, null, 'failed rejected');
  });

  test('Rejects bill due reminder', () {
    final res = TransactionMessageParser.parse(
      'Your HDFC Credit Card bill of Rs. 12,450 is due on 05-Jan-27. Min due Rs. 625.',
      timestamp: fixedTime,
    );
    expectEqual(res, null, 'bill due rejected');
  });

  test('Rejects promotional loan message', () {
    final res = TransactionMessageParser.parse(
      'Get pre-approved loan of Rs. 5,00,000! Apply now.',
      timestamp: fixedTime,
    );
    expectEqual(res, null, 'promo rejected');
  });

  test('Rejects UPI payment request', () {
    final res = TransactionMessageParser.parse(
      'Rahul has requested Rs 500 from you on PhonePe.',
      timestamp: fixedTime,
    );
    expectEqual(res, null, 'request rejected');
  });

  test('Deduplication key matches by reference ID', () {
    final a = TransactionMessageParser.parse(
      'Sent Rs.450.00 From HDFC Bank A/C *1234 To SWIGGY Ref 635123456789',
      source: 'sms',
      timestamp: fixedTime,
    )!;
    final b = TransactionMessageParser.parse(
      'Paid ₹450 to Swiggy. UPI Ref: 635123456789',
      source: 'notification',
      timestamp: fixedTime.add(const Duration(seconds: 15)),
    )!;
    expectEqual(a.buildDedupKey(), b.buildDedupKey(), 'dedup key match');
  });

  print('\nAll $passed parser tests passed!');
}

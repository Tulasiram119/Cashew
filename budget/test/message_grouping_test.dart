import 'package:budget/pages/pendingTransactionsPage.dart';
import 'package:budget/struct/messageTransactionService.dart';
import 'package:flutter_test/flutter_test.dart';

PendingMessageTransaction item(String id, DateTime date) {
  return PendingMessageTransaction(
    id: id,
    dedupKey: id,
    amount: 1,
    isIncome: false,
    title: id,
    date: date,
    rawMessage: id,
    source: 'sms',
  );
}

void main() {
  test('groupByDay splits at midnight and sorts newest first', () {
    final Map<String, List<PendingMessageTransaction>> groups = groupByDay(
      [
        item('old', DateTime(2026, 2, 27, 23, 59)),
        item('yesterday', DateTime(2026, 2, 28)),
        item('morning', DateTime(2026, 3, 1)),
        item('noon', DateTime(2026, 3, 1, 12)),
      ],
      DateTime(2026, 3, 1, 18),
    );

    expect(groups.keys, ['today', 'yesterday', 'msg-earlier']);
    expect(groups['today']!.map((e) => e.id), ['noon', 'morning']);
    expect(groups['yesterday']!.single.id, 'yesterday');
    expect(groups['msg-earlier']!.single.id, 'old');
  });
}

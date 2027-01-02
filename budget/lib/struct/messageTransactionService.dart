import 'dart:async';
import 'dart:convert';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/pages/autoTransactionsPageEmail.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/struct/transactionMessageParser.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/transactionEntry/transactionEntry.dart';
import 'package:budget/widgets/transactionEntry/transactionLabel.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:notification_listener_service/notification_event.dart';
import 'package:notification_listener_service/notification_listener_service.dart';

class PendingMessageTransaction {
  final String id;
  final String dedupKey;
  final double amount; // Always positive magnitude; direction is in isIncome
  final bool isIncome;
  final String? currencyCode;
  final String title;
  final String? categoryPk;
  final String? subCategoryPk;
  final String? walletPk;
  final String? accountLast4;
  final String? referenceId;
  final DateTime date;
  final String rawMessage;
  final String? sender;
  final String source; // "sms", "notification", "mail", "manual"
  final double confidence;
  final bool matchedByTemplate;
  final String? transactionPk;
  final DateTime? resolvedAt;

  const PendingMessageTransaction({
    required this.id,
    required this.dedupKey,
    required this.amount,
    required this.isIncome,
    this.currencyCode,
    required this.title,
    this.categoryPk,
    this.subCategoryPk,
    this.walletPk,
    this.accountLast4,
    this.referenceId,
    required this.date,
    required this.rawMessage,
    this.sender,
    required this.source,
    this.confidence = 0.8,
    this.matchedByTemplate = false,
    this.transactionPk,
    this.resolvedAt,
  });

  double get signedAmount => isIncome ? amount.abs() : -amount.abs();

  PendingMessageTransaction copyWith({
    String? title,
    double? amount,
    bool? isIncome,
    String? categoryPk,
    bool clearCategory = false,
    String? subCategoryPk,
    bool clearSubCategory = false,
    String? walletPk,
    DateTime? date,
    String? transactionPk,
    DateTime? resolvedAt,
    bool clearResolvedAt = false,
  }) {
    return PendingMessageTransaction(
      id: id,
      dedupKey: dedupKey,
      amount: amount ?? this.amount,
      isIncome: isIncome ?? this.isIncome,
      currencyCode: currencyCode,
      title: title ?? this.title,
      categoryPk: clearCategory ? null : (categoryPk ?? this.categoryPk),
      subCategoryPk:
          clearSubCategory ? null : (subCategoryPk ?? this.subCategoryPk),
      walletPk: walletPk ?? this.walletPk,
      accountLast4: accountLast4,
      referenceId: referenceId,
      date: date ?? this.date,
      rawMessage: rawMessage,
      sender: sender,
      source: source,
      confidence: confidence,
      matchedByTemplate: matchedByTemplate,
      transactionPk: transactionPk ?? this.transactionPk,
      resolvedAt: clearResolvedAt ? null : (resolvedAt ?? this.resolvedAt),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'dedupKey': dedupKey,
        'amount': amount,
        'isIncome': isIncome,
        'currencyCode': currencyCode,
        'title': title,
        'categoryPk': categoryPk,
        'subCategoryPk': subCategoryPk,
        'walletPk': walletPk,
        'accountLast4': accountLast4,
        'referenceId': referenceId,
        'date': date.toIso8601String(),
        'rawMessage': rawMessage,
        'sender': sender,
        'source': source,
        'confidence': confidence,
        'matchedByTemplate': matchedByTemplate,
        'transactionPk': transactionPk,
        'resolvedAt': resolvedAt?.toIso8601String(),
      };

  static PendingMessageTransaction? fromJson(Map<String, dynamic> json) {
    try {
      final double amount = (json['amount'] as num).toDouble().abs();
      if (amount <= 0) return null;
      return PendingMessageTransaction(
        id: json['id']?.toString() ?? uuid.v4(),
        dedupKey: json['dedupKey']?.toString() ?? uuid.v4(),
        amount: amount,
        isIncome: json['isIncome'] == true,
        currencyCode: json['currencyCode']?.toString(),
        title: json['title']?.toString() ?? 'Transaction',
        categoryPk: json['categoryPk']?.toString(),
        subCategoryPk: json['subCategoryPk']?.toString(),
        walletPk: json['walletPk']?.toString(),
        accountLast4: json['accountLast4']?.toString(),
        referenceId: json['referenceId']?.toString(),
        date: DateTime.tryParse(json['date']?.toString() ?? '') ??
            DateTime.now(),
        rawMessage: json['rawMessage']?.toString() ?? '',
        sender: json['sender']?.toString(),
        source: json['source']?.toString() ?? 'sms',
        confidence: (json['confidence'] as num?)?.toDouble() ?? 0.8,
        matchedByTemplate: json['matchedByTemplate'] == true,
        transactionPk: json['transactionPk']?.toString(),
        resolvedAt: json['resolvedAt'] != null
            ? DateTime.tryParse(json['resolvedAt'].toString())
            : null,
      );
    } catch (_) {
      return null;
    }
  }
}

class MessageTransactionService {
  MessageTransactionService._();

  static const MethodChannel _channel =
      MethodChannel('com.budget.tracker_app/message_capture');

  static const String _pendingPrefsKey = 'pendingMessageTransactions';
  static const String _addedPrefsKey = 'addedMessageTransactions';
  static const String _dismissedPrefsKey = 'dismissedMessageTransactions';
  static const String _processedKeysPrefsKey = 'processedMessageDedupKeys';
  static const int _maxProcessedKeys = 500;
  static const int _maxPendingItems = 200;
  static const int _maxHistoryItems = 200;

  static final ValueNotifier<List<PendingMessageTransaction>>
      pendingTransactionsNotifier =
      ValueNotifier<List<PendingMessageTransaction>>([]);
  static final ValueNotifier<List<PendingMessageTransaction>>
      addedTransactionsNotifier =
      ValueNotifier<List<PendingMessageTransaction>>([]);
  static final ValueNotifier<List<PendingMessageTransaction>>
      dismissedTransactionsNotifier =
      ValueNotifier<List<PendingMessageTransaction>>([]);

  static bool _initialized = false;
  static final List<String> _processedDedupKeys = [];
  static final Set<String> _processedDedupKeySet = {};

  static bool get isAndroidNative =>
      !kIsWeb && getPlatform(ignoreEmulation: true) == PlatformOS.isAndroid;

  static Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    await _loadPersistedState();

    if (!isAndroidNative) return;

    _channel.setMethodCallHandler((MethodCall call) async {
      if (call.method == 'onSmsReceived' && call.arguments is Map) {
        final Map<dynamic, dynamic> data =
            call.arguments as Map<dynamic, dynamic>;
        final String id = data['id']?.toString() ?? '';
        final String sender = data['sender']?.toString() ?? 'Unknown';
        final String body = data['body']?.toString() ?? '';
        final int tsMillis = (data['timestamp'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch;
        final PendingMessageTransaction? added = await processIncomingMessage(
          body: body,
          sender: sender,
          timestamp: DateTime.fromMillisecondsSinceEpoch(tsMillis),
          source: 'sms',
          sourceId: id,
        );
        if (id.isNotEmpty) {
          await clearBufferedSms(ids: [id]);
        }
        if (added != null) {
          openSnackbar(
            SnackbarMessage(
              title: 'msg-detected'.tr(),
              description:
                  '${added.title} (${added.isIncome ? "+" : "-"}${added.amount.toStringAsFixed(2)})',
              icon: appStateSettings['outlinedIcons']
                  ? Icons.sms_outlined
                  : Icons.sms_rounded,
            ),
          );
        }
      }
    });

    await setSmsCaptureEnabled(appStateSettings['smsScanning'] == true);
    if (appStateSettings['smsScanning'] == true) {
      await drainBufferedSms();
    }
  }

  static List<PendingMessageTransaction> _decodeList(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    final List<dynamic> decoded = json.decode(raw) as List<dynamic>;
    final List<PendingMessageTransaction> loaded = [];
    for (final item in decoded) {
      if (item is Map<String, dynamic>) {
        final parsed = PendingMessageTransaction.fromJson(item);
        if (parsed != null) loaded.add(parsed);
      }
    }
    return loaded;
  }

  static Future<void> _loadPersistedState() async {
    try {
      pendingTransactionsNotifier.value =
          _decodeList(sharedPreferences.getString(_pendingPrefsKey));
      addedTransactionsNotifier.value =
          _decodeList(sharedPreferences.getString(_addedPrefsKey));
      dismissedTransactionsNotifier.value =
          _decodeList(sharedPreferences.getString(_dismissedPrefsKey));

      final String? rawKeys =
          sharedPreferences.getString(_processedKeysPrefsKey);
      if (rawKeys != null && rawKeys.isNotEmpty) {
        final List<dynamic> decodedKeys = json.decode(rawKeys) as List<dynamic>;
        _processedDedupKeys
          ..clear()
          ..addAll(decodedKeys.map((e) => e.toString()));
        _processedDedupKeySet
          ..clear()
          ..addAll(_processedDedupKeys);
      }
    } catch (e) {
      print('Error loading pending message transactions: $e');
    }
  }

  static Future<void> _persistQueue() async {
    final List<PendingMessageTransaction> trimmed =
        pendingTransactionsNotifier.value.take(_maxPendingItems).toList();
    await sharedPreferences.setString(
      _pendingPrefsKey,
      json.encode(trimmed.map((e) => e.toJson()).toList()),
    );
  }

  static Future<void> _persistAdded() async {
    final List<PendingMessageTransaction> trimmed =
        addedTransactionsNotifier.value.take(_maxHistoryItems).toList();
    await sharedPreferences.setString(
      _addedPrefsKey,
      json.encode(trimmed.map((e) => e.toJson()).toList()),
    );
  }

  static Future<void> _persistDismissed() async {
    final List<PendingMessageTransaction> trimmed =
        dismissedTransactionsNotifier.value.take(_maxHistoryItems).toList();
    await sharedPreferences.setString(
      _dismissedPrefsKey,
      json.encode(trimmed.map((e) => e.toJson()).toList()),
    );
  }

  static Future<void> _rememberDedupKeys(Iterable<String> keys) async {
    bool changed = false;
    for (final String key in keys) {
      if (key.isEmpty || _processedDedupKeySet.contains(key)) continue;
      _processedDedupKeys.add(key);
      _processedDedupKeySet.add(key);
      changed = true;
    }
    if (!changed) return;
    while (_processedDedupKeys.length > _maxProcessedKeys) {
      final String removed = _processedDedupKeys.removeAt(0);
      _processedDedupKeySet.remove(removed);
    }
    await sharedPreferences.setString(
      _processedKeysPrefsKey,
      json.encode(_processedDedupKeys),
    );
  }

  static Future<bool> hasSmsPermission() async {
    if (!isAndroidNative) return false;
    try {
      final bool? granted =
          await _channel.invokeMethod<bool>('hasSmsPermission');
      return granted == true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> requestSmsPermission() async {
    if (!isAndroidNative) return false;
    try {
      final bool? granted =
          await _channel.invokeMethod<bool>('requestSmsPermission');
      return granted == true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setSmsCaptureEnabled(bool enabled) async {
    if (!isAndroidNative) return;
    try {
      await _channel.invokeMethod('setSmsCaptureEnabled', {'enabled': enabled});
    } catch (_) {}
  }

  static Future<void> clearBufferedSms({List<String>? ids}) async {
    if (!isAndroidNative) return;
    try {
      await _channel.invokeMethod('clearBufferedSms', {'ids': ids});
    } catch (_) {}
  }

  /// Processes any SMS captured by [SmsTransactionReceiver] while Cashew was closed.
  static Future<int> drainBufferedSms() async {
    if (!isAndroidNative) return 0;
    if (appStateSettings['smsScanning'] != true) return 0;
    try {
      final List<dynamic>? buffered =
          await _channel.invokeMethod<List<dynamic>>('getBufferedSms');
      if (buffered == null || buffered.isEmpty) return 0;

      int addedCount = 0;
      final List<String> processedIds = [];
      for (final dynamic item in buffered) {
        if (item is! Map) continue;
        final String id = item['id']?.toString() ?? '';
        final String sender = item['sender']?.toString() ?? 'Unknown';
        final String body = item['body']?.toString() ?? '';
        final int tsMillis = (item['timestamp'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch;

        final PendingMessageTransaction? added = await processIncomingMessage(
          body: body,
          sender: sender,
          timestamp: DateTime.fromMillisecondsSinceEpoch(tsMillis),
          source: 'sms',
          sourceId: id,
        );
        if (added != null) addedCount++;
        if (id.isNotEmpty) processedIds.add(id);
      }

      if (processedIds.isNotEmpty) {
        await clearBufferedSms(ids: processedIds);
      }
      return addedCount;
    } catch (e) {
      print('Error draining buffered SMS: $e');
      return 0;
    }
  }

  /// Scans recent Android SMS inbox messages and queues newly detected transactions.
  static Future<int> scanSmsInbox({
    Duration lookback = const Duration(days: 7),
    int limit = 250,
  }) async {
    if (!isAndroidNative) return 0;
    final bool hasPerm = await hasSmsPermission();
    if (!hasPerm) {
      final bool granted = await requestSmsPermission();
      if (!granted) return -1;
    }

    final int sinceTimestamp =
        DateTime.now().subtract(lookback).millisecondsSinceEpoch;
    try {
      final List<dynamic>? messages = await _channel.invokeMethod<List<dynamic>>(
        'readRecentSms',
        {'sinceTimestamp': sinceTimestamp, 'limit': limit},
      );
      if (messages == null || messages.isEmpty) return 0;

      int addedCount = 0;
      for (final dynamic item in messages) {
        if (item is! Map) continue;
        final String id = item['id']?.toString() ?? '';
        final String sender = item['sender']?.toString() ?? 'Unknown';
        final String body = item['body']?.toString() ?? '';
        final int tsMillis = (item['timestamp'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch;

        final PendingMessageTransaction? added = await processIncomingMessage(
          body: body,
          sender: sender,
          timestamp: DateTime.fromMillisecondsSinceEpoch(tsMillis),
          source: 'sms',
          sourceId: id,
        );
        if (added != null) addedCount++;
      }

      await updateSettings(
        'lastSmsScanTimestamp',
        DateTime.now().millisecondsSinceEpoch,
        updateGlobalState: false,
      );
      return addedCount;
    } catch (e) {
      print('Error scanning SMS inbox: $e');
      return 0;
    }
  }

  /// Handles an incoming Android notification event from `notification_listener_service`.
  static Future<PendingMessageTransaction?> processNotificationEvent(
    ServiceNotificationEvent event,
  ) async {
    // Skip removed notifications and Cashew's own notifications
    if (event.hasRemoved == true) return null;
    final String packageName = event.packageName ?? '';
    if (packageName == 'com.budget.app') return null;

    final String title = event.title?.trim() ?? '';
    final String content = event.content?.trim() ?? '';
    final String captureId = event.captureId ?? '';
    if (captureId.isNotEmpty) return _processMail(event, captureId);

    final String combined = [title, content].where((s) => s.isNotEmpty).join('\n');
    if (combined.length < 10) return null;

    final String formattedForTemplates = getNotificationMessage(event);
    recentCapturedNotifications.insert(0, formattedForTemplates);
    if (recentCapturedNotifications.length > 50) {
      recentCapturedNotifications.removeRange(
        50,
        recentCapturedNotifications.length,
      );
    }

    // Try user templates against the formatted notification first, then smart parser.
    return processIncomingMessage(
      body: combined,
      templateMessage: formattedForTemplates,
      sender: packageName.isNotEmpty ? packageName : title,
      timestamp: DateTime.now(),
      source: 'notification',
    );
  }

  static Future<PendingMessageTransaction?> _processMail(
    ServiceNotificationEvent event,
    String captureId,
  ) async {
    // Every mail is also posted on its own
    if (event.isGroupSummary == true) return null;
    final String sender = event.title?.trim() ?? '';
    final String text = (event.fullContent ?? event.content ?? '').trim();
    PendingMessageTransaction? added;
    if (TransactionMessageParser.isBankSender(
      sender,
      extraSenders: appStateSettings['mailBankSenders']?.toString() ?? '',
    )) {
      event.content = text;
      final String formattedForTemplates = getNotificationMessage(event);
      recentCapturedNotifications.insert(0, formattedForTemplates);
      if (recentCapturedNotifications.length > 50) {
        recentCapturedNotifications.removeLast();
      }
      added = await processIncomingMessage(
        body: TransactionMessageParser.removeMailFooter(text),
        templateMessage: formattedForTemplates,
        sender: sender,
        timestamp: (event.timestamp ?? 0) > 0
            ? DateTime.fromMillisecondsSinceEpoch(event.timestamp!)
            : DateTime.now(),
        source: 'mail',
        sourceId: captureId,
      );
    }
    if (isAndroidNative) {
      await NotificationListenerService.clearCapturedMail([captureId]);
    }
    return added;
  }

  static Future<void> setMailCaptureEnabled(bool enabled) async {
    if (!isAndroidNative) return;
    try {
      await NotificationListenerService.setMailCaptureEnabled(enabled);
    } catch (_) {}
  }

  /// Processes bank mail that arrived while Cashew was closed.
  static Future<void> drainCapturedMail() async {
    if (!isAndroidNative) return;
    try {
      for (final ServiceNotificationEvent event
          in await NotificationListenerService.getCapturedMail()) {
        await processNotificationEvent(event);
      }
    } catch (e) {
      print('Error reading captured mail: $e');
    }
  }

  /// Banks can send both a mail and another message about the same payment,
  /// which do not always have the same reference.
  static bool isSamePaymentFromMail(
    PendingMessageTransaction a,
    PendingMessageTransaction b,
  ) {
    if (a.source == b.source) return false;
    if (a.source != 'mail' && b.source != 'mail') return false;
    if (a.isIncome != b.isIncome || a.amount != b.amount) return false;
    if (a.date.difference(b.date).abs() > const Duration(minutes: 10)) {
      return false;
    }
    final String? accountA = a.accountLast4;
    final String? accountB = b.accountLast4;
    if (accountA != null &&
        accountB != null &&
        !accountA.endsWith(accountB) &&
        !accountB.endsWith(accountA)) return false;
    // Two bank reference numbers that differ are two payments
    final RegExp bankReference = RegExp(r'^\d{12}$');
    return !(bankReference.hasMatch(a.referenceId ?? '') &&
        bankReference.hasMatch(b.referenceId ?? '') &&
        a.referenceId != b.referenceId);
  }

  /// Parses [body] using user-defined [ScannerTemplate]s first, falling back to
  /// [TransactionMessageParser]. If matched and not a duplicate, enqueues it.
  static Future<PendingMessageTransaction?> processIncomingMessage({
    required String body,
    String? templateMessage,
    String? sender,
    DateTime? timestamp,
    required String source,
    String? sourceId,
    bool ignoreDuplicate = false,
  }) async {
    final DateTime msgDate = timestamp ?? DateTime.now();

    if (!ignoreDuplicate &&
        sourceId != null &&
        sourceId.isNotEmpty &&
        _processedDedupKeySet.contains('src:$sourceId')) {
      return null;
    }

    PendingMessageTransaction? candidate;

    // 1. Check existing user-defined ScannerTemplates first
    try {
      final List<ScannerTemplate> templates =
          await database.getAllScannerTemplates();
      final String templateInput = templateMessage ?? body;
      for (final ScannerTemplate template in templates) {
        if (template.contains.isNotEmpty &&
            templateInput.contains(template.contains)) {
          final String? tTitle = getTransactionTitleFromEmail(
            templateInput,
            template.titleTransactionBefore,
            template.titleTransactionAfter,
          );
          final double? tAmount = getTransactionAmountFromEmail(
            templateInput,
            template.amountTransactionBefore,
            template.amountTransactionAfter,
          );
          if (tAmount != null && tAmount != 0 && tTitle != null) {
            final String? matchedCategoryPk = await _resolveCategoryPk(
              tTitle,
              fallbackCategoryPk: template.defaultCategoryFk,
            );
            // The template amount carries no sign, so take the direction from
            // the category, then from the message wording
            final TransactionCategory? matchedCategory =
                matchedCategoryPk == null
                    ? null
                    : await database
                        .getCategoryInstanceOrNull(matchedCategoryPk);
            final bool isIncome = matchedCategory?.income ??
                TransactionMessageParser.parse(body)?.isIncome ??
                false;
            final String? matchedWalletPk = await _resolveWalletPk(
              preferredWalletPk: template.walletFk,
            );
            final String dedupKey =
                'tpl:${isIncome ? "cr" : "dr"}:${tAmount.abs().toStringAsFixed(2)}:${msgDate.millisecondsSinceEpoch ~/ (2 * 60 * 1000)}:${tTitle.toLowerCase()}';
            candidate = PendingMessageTransaction(
              id: uuid.v4(),
              dedupKey: dedupKey,
              amount: tAmount.abs(),
              isIncome: isIncome,
              title: tTitle.trim().isEmpty ? 'Transaction' : tTitle.trim(),
              categoryPk: matchedCategoryPk,
              walletPk: matchedWalletPk,
              date: msgDate,
              rawMessage: body.trim(),
              sender: sender,
              source: source,
              confidence: 1.0,
              matchedByTemplate: true,
            );
            break;
          }
        }
      }
    } catch (_) {}

    // 2. Fall back to built-in smart regex parser
    if (candidate == null) {
      final ParsedTransactionMessage? parsed = TransactionMessageParser.parse(
        body,
        sender: sender,
        timestamp: msgDate,
        source: source,
      );
      if (parsed == null) return null;

      final String? matchedCategoryPk = await _resolveCategoryPk(parsed.title);
      final String? matchedWalletPk = await _resolveWalletPk(
        accountLast4: parsed.accountLast4,
      );

      candidate = PendingMessageTransaction(
        id: uuid.v4(),
        dedupKey: parsed.buildDedupKey(),
        amount: parsed.amount,
        isIncome: parsed.isIncome,
        currencyCode: parsed.currencyCode,
        title: parsed.title,
        categoryPk: matchedCategoryPk,
        walletPk: matchedWalletPk,
        accountLast4: parsed.accountLast4,
        referenceId: parsed.referenceId,
        date: parsed.date,
        rawMessage: parsed.rawMessage,
        sender: parsed.sender,
        source: source,
        confidence: parsed.confidence,
        matchedByTemplate: false,
      );
    }

    // 3. Deduplicate against processed history and currently queued items
    if (!ignoreDuplicate) {
      if (_processedDedupKeySet.contains(candidate.dedupKey)) return null;
      final bool alreadyQueued = pendingTransactionsNotifier.value
          .any((e) => e.dedupKey == candidate!.dedupKey);
      if (alreadyQueued) return null;
      final bool isSamePayment = [
        ...pendingTransactionsNotifier.value,
        ...addedTransactionsNotifier.value,
        ...dismissedTransactionsNotifier.value,
      ].any((e) => isSamePaymentFromMail(e, candidate!));
      if (isSamePayment) return null;
    }

    // 4. Add to queue & persist
    final List<PendingMessageTransaction> next = [
      candidate,
      ...pendingTransactionsNotifier.value,
    ];
    if (next.length > _maxPendingItems) {
      next.removeRange(_maxPendingItems, next.length);
    }
    pendingTransactionsNotifier.value = next;
    await _persistQueue();
    await _rememberDedupKeys([
      candidate.dedupKey,
      if (sourceId != null && sourceId.isNotEmpty) 'src:$sourceId',
    ]);
    return candidate;
  }

  static Future<String?> _resolveCategoryPk(
    String title, {
    String? fallbackCategoryPk,
  }) async {
    try {
      final TransactionAssociatedTitleWithCategory? foundTitle =
          (await database.getSimilarAssociatedTitles(title: title, limit: 1))
              .firstOrNull;
      if (foundTitle?.category != null) {
        return foundTitle!.category.categoryPk;
      }
      if (fallbackCategoryPk != null &&
          fallbackCategoryPk.isNotEmpty &&
          fallbackCategoryPk != '-1') {
        final TransactionCategory? cat =
            await database.getCategoryInstanceOrNull(fallbackCategoryPk);
        if (cat != null) return cat.categoryPk;
      }
    } catch (_) {}
    return null;
  }

  static Future<String?> _resolveWalletPk({
    String? accountLast4,
    String? preferredWalletPk,
  }) async {
    try {
      if (preferredWalletPk != null &&
          preferredWalletPk.isNotEmpty &&
          preferredWalletPk != '-1') {
        final TransactionWallet? wallet =
            await database.getWalletInstanceOrNull(preferredWalletPk);
        if (wallet != null) return wallet.walletPk;
      }

      if (accountLast4 != null && accountLast4.isNotEmpty) {
        final List<TransactionWallet> allWallets =
            await database.getAllWallets();
        for (final TransactionWallet wallet in allWallets) {
          if (wallet.name.contains(accountLast4)) {
            return wallet.walletPk;
          }
        }
      }
    } catch (_) {}
    return appStateSettings['selectedWalletPk']?.toString() ?? '0';
  }

  static Future<void> updatePendingItem(
      PendingMessageTransaction updated) async {
    final List<PendingMessageTransaction> list =
        List<PendingMessageTransaction>.from(pendingTransactionsNotifier.value);
    final int idx = list.indexWhere((e) => e.id == updated.id);
    if (idx == -1) return;
    list[idx] = updated;
    pendingTransactionsNotifier.value = list;
    await _persistQueue();
  }

  static Future<void> dismissPendingTransaction(
    String id, {
    bool recordHistory = true,
  }) async {
    PendingMessageTransaction? removed;
    final List<PendingMessageTransaction> next = [];
    for (final e in pendingTransactionsNotifier.value) {
      if (e.id == id) {
        removed = e;
      } else {
        next.add(e);
      }
    }
    pendingTransactionsNotifier.value = next;
    await _persistQueue();

    if (recordHistory && removed != null) {
      dismissedTransactionsNotifier.value = [
        removed.copyWith(resolvedAt: DateTime.now()),
        ...dismissedTransactionsNotifier.value.where((e) => e.id != removed!.id),
      ].take(_maxHistoryItems).toList();
      await _persistDismissed();
    }
  }

  static Future<void> recordAddedFromManualEdit(
      PendingMessageTransaction item) async {
    await dismissPendingTransaction(item.id, recordHistory: false);
    addedTransactionsNotifier.value = [
      item.copyWith(resolvedAt: DateTime.now()),
      ...addedTransactionsNotifier.value.where((e) => e.id != item.id),
    ].take(_maxHistoryItems).toList();
    await _persistAdded();
  }

  /// Deletes the transaction created from a message and queues it again
  static Future<void> undoAdd(String id) async {
    final PendingMessageTransaction? item =
        addedTransactionsNotifier.value.where((e) => e.id == id).firstOrNull;
    if (item == null) return;
    addedTransactionsNotifier.value =
        addedTransactionsNotifier.value.where((e) => e.id != id).toList();
    await _persistAdded();
    final String? transactionPk = item.transactionPk;
    if (transactionPk != null) {
      await database.deleteTransaction(transactionPk);
    }
    pendingTransactionsNotifier.value = [
      item.copyWith(clearResolvedAt: true),
      ...pendingTransactionsNotifier.value,
    ];
    await _persistQueue();
  }

  static Future<void> restoreDismissedTransaction(String id) async {
    PendingMessageTransaction? target;
    final List<PendingMessageTransaction> remaining = [];
    for (final e in dismissedTransactionsNotifier.value) {
      if (e.id == id) {
        target = e;
      } else {
        remaining.add(e);
      }
    }
    if (target == null) return;
    dismissedTransactionsNotifier.value = remaining;
    pendingTransactionsNotifier.value = [
      target.copyWith(clearResolvedAt: true),
      ...pendingTransactionsNotifier.value.where((e) => e.id != target!.id),
    ];
    await _persistDismissed();
    await _persistQueue();
  }

  static Future<void> removeDismissedTransaction(String id) async {
    dismissedTransactionsNotifier.value = dismissedTransactionsNotifier.value
        .where((e) => e.id != id)
        .toList();
    await _persistDismissed();
  }

  static Future<void> clearDismissedHistory() async {
    dismissedTransactionsNotifier.value = [];
    await _persistDismissed();
  }

  static Future<void> clearAddedHistory() async {
    addedTransactionsNotifier.value = [];
    await _persistAdded();
  }

  static Future<void> clearAllPending() async {
    final DateTime now = DateTime.now();
    final List<PendingMessageTransaction> moving =
        pendingTransactionsNotifier.value
            .map((e) => e.copyWith(resolvedAt: now))
            .toList();
    pendingTransactionsNotifier.value = [];
    await _persistQueue();
    if (moving.isNotEmpty) {
      dismissedTransactionsNotifier.value = [
        ...moving,
        ...dismissedTransactionsNotifier.value,
      ].take(_maxHistoryItems).toList();
      await _persistDismissed();
    }
  }

  static Future<Transaction?> confirmPendingTransaction(
    PendingMessageTransaction item, {
    TransactionCategory? categoryOverride,
    TransactionCategory? subCategoryOverride,
    TransactionWallet? walletOverride,
    bool showSnackbar = true,
  }) async {
    final String? categoryPk = categoryOverride?.categoryPk ?? item.categoryPk;
    if (categoryPk == null || categoryPk.isEmpty || categoryPk == '-1') {
      return null;
    }

    final TransactionCategory? category = categoryOverride ??
        await database.getCategoryInstanceOrNull(categoryPk);
    if (category == null) return null;

    final String walletPk = walletOverride?.walletPk ??
        item.walletPk ??
        appStateSettings['selectedWalletPk']?.toString() ??
        '0';

    // A second tap, or "Approve Ready" while a card is saving, must not insert
    // the same item twice
    if (!_confirmingIds.add(item.id)) return null;
    try {
      return await _insertPendingTransaction(
        item,
        category: category,
        subCategoryPk: subCategoryOverride?.categoryPk ?? item.subCategoryPk,
        walletPk: walletPk,
        showSnackbar: showSnackbar,
      );
    } finally {
      _confirmingIds.remove(item.id);
    }
  }

  static final Set<String> _confirmingIds = {};

  static Future<Transaction?> _insertPendingTransaction(
    PendingMessageTransaction item, {
    required TransactionCategory category,
    required String? subCategoryPk,
    required String walletPk,
    required bool showSnackbar,
  }) async {
    // Already added or dismissed
    if (!pendingTransactionsNotifier.value.any((e) => e.id == item.id)) {
      return null;
    }

    final String note = _buildTransactionNote(item);
    final double signedAmount =
        item.isIncome ? item.amount.abs() : -item.amount.abs();

    final int? rowId = await database.createOrUpdateTransaction(
      Transaction(
        transactionPk: '-1',
        name: item.title.trim(),
        amount: signedAmount,
        note: note,
        categoryFk: category.categoryPk,
        subCategoryFk: subCategoryPk,
        walletFk: walletPk,
        dateCreated: item.date,
        income: item.isIncome,
        paid: true,
        skipPaid: false,
        methodAdded: MethodAdded.email,
      ),
      insert: true,
    );

    if (item.title.trim().isNotEmpty) {
      await addAssociatedTitles(item.title.trim(), category);
    }

    await dismissPendingTransaction(item.id, recordHistory: false);

    if (rowId != null) {
      final Transaction added = await database.getTransactionFromRowId(rowId);
      addedTransactionsNotifier.value = [
        item.copyWith(
          categoryPk: category.categoryPk,
          subCategoryPk: subCategoryPk,
          walletPk: walletPk,
          transactionPk: added.transactionPk,
          resolvedAt: DateTime.now(),
        ),
        ...addedTransactionsNotifier.value.where((e) => e.id != item.id),
      ].take(_maxHistoryItems).toList();
      await _persistAdded();
      flashTransaction(added.transactionPk);
      if (showSnackbar) {
        openSnackbar(
          SnackbarMessage(
            title: 'msg-added-one'.tr(),
            description: await getTransactionLabel(added),
            icon: appStateSettings['outlinedIcons']
                ? Icons.check_circle_outline
                : Icons.check_circle_rounded,
          ),
        );
      }
      return added;
    }
    return null;
  }

  static Future<int> confirmAllReadyPending() async {
    final List<PendingMessageTransaction> ready = pendingTransactionsNotifier
        .value
        .where((e) => e.categoryPk != null && e.categoryPk!.isNotEmpty)
        .toList();
    int added = 0;
    for (final item in ready) {
      final Transaction? tx = await confirmPendingTransaction(
        item,
        showSnackbar: false,
      );
      if (tx != null) added++;
    }
    if (added > 0) {
      openSnackbar(
        SnackbarMessage(
          title: 'msg-added-count'.tr(namedArgs: {'count': added.toString()}),
          icon: appStateSettings['outlinedIcons']
              ? Icons.done_all_outlined
              : Icons.done_all_rounded,
        ),
      );
    }
    return added;
  }

  static String _buildTransactionNote(PendingMessageTransaction item) {
    final List<String> parts = [];
    if (item.accountLast4 != null && item.accountLast4!.isNotEmpty) {
      parts.add('Account ••${item.accountLast4}');
    }
    if (item.referenceId != null && item.referenceId!.isNotEmpty) {
      parts.add('Ref: ${item.referenceId}');
    }
    final String sourceLabel = item.source == 'sms'
        ? 'SMS'
        : item.source == 'notification'
            ? 'Notification'
            : item.source == 'mail'
                ? 'Mail'
                : 'Message';
    parts.add('Auto-captured from $sourceLabel');
    return parts.join(' • ');
  }
}

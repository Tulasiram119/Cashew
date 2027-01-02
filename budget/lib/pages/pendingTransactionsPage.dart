import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/pages/autoTransactionsPageEmail.dart';
import 'package:budget/pages/editWalletsPage.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/messageTransactionService.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/categoryIcon.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/statusBox.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/textInput.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

/// Compact Home page banner displayed only when there are captured transactions
/// waiting in the pending review queue.
class PendingTransactionsBanner extends StatelessWidget {
  const PendingTransactionsBanner({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<PendingMessageTransaction>>(
      valueListenable: MessageTransactionService.pendingTransactionsNotifier,
      builder: (context, pending, _) {
        if (pending.isEmpty) return const SizedBox.shrink();
        final Color accent = Theme.of(context).colorScheme.primary;
        return Padding(
          padding: const EdgeInsetsDirectional.only(
            start: 13,
            end: 13,
            bottom: 10,
            top: 2,
          ),
          child: Tappable(
            borderRadius: 15,
            color: appStateSettings['materialYou']
                ? Theme.of(context).colorScheme.secondaryContainer
                : getColor(context, 'lightDarkAccentHeavyLight'),
            onTap: () {
              pushRoute(context, const PendingTransactionsPage());
            },
            child: Padding(
              padding: const EdgeInsetsDirectional.symmetric(
                horizontal: 14,
                vertical: 12,
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      appStateSettings['outlinedIcons']
                          ? Icons.sms_outlined
                          : Icons.sms_rounded,
                      color: accent,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextFont(
                          text: 'msg-pending-count'.tr(
                              namedArgs: {'count': pending.length.toString()}),
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                        TextFont(
                          text: 'msg-banner-description'.tr(),
                          fontSize: 12.5,
                          textColor: getColor(context, 'textLight'),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    appStateSettings['outlinedIcons']
                        ? Icons.chevron_right_outlined
                        : Icons.chevron_right_rounded,
                    color: getColor(context, 'textLight'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Persistent app-bar icon button with a live pending count badge.
/// Always stays visible so users can reach Message Transactions history
/// and scan controls even when the pending queue is empty.
class PendingTransactionsIconButton extends StatelessWidget {
  final EdgeInsetsGeometry padding;

  const PendingTransactionsIconButton({
    Key? key,
    this.padding = const EdgeInsetsDirectional.all(15),
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<PendingMessageTransaction>>(
      valueListenable: MessageTransactionService.pendingTransactionsNotifier,
      builder: (context, pending, _) {
        final int count = pending.length;
        final ColorScheme scheme = Theme.of(context).colorScheme;
        final IconData iconData = count > 0
            ? (appStateSettings['outlinedIcons']
                ? Icons.mark_email_unread_outlined
                : Icons.mark_email_unread_rounded)
            : (appStateSettings['outlinedIcons']
                ? Icons.inbox_outlined
                : Icons.inbox_rounded);

        return Tooltip(
          message: count > 0
              ? 'msg-pending-tooltip'.tr(namedArgs: {'count': count.toString()})
              : 'msg-transactions'.tr(),
          child: IconButton(
            padding: padding,
            onPressed: () {
              pushRoute(context, const PendingTransactionsPage());
            },
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(iconData),
                if (count > 0)
                  Positioned(
                    right: -6,
                    top: -5,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1.5,
                      ),
                      constraints: const BoxConstraints(minWidth: 17),
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        count > 99 ? '99+' : '$count',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: scheme.onPrimary,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          height: 1.1,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class PendingTransactionsPage extends StatefulWidget {
  final int initialTabIndex;

  const PendingTransactionsPage({
    Key? key,
    this.initialTabIndex = 0,
  }) : super(key: key);

  @override
  State<PendingTransactionsPage> createState() =>
      _PendingTransactionsPageState();
}

class _PendingTransactionsPageState extends State<PendingTransactionsPage> {
  bool _isScanning = false;
  late int _selectedTab; // 0 = Pending, 1 = Added, 2 = Dismissed

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTabIndex.clamp(0, 2).toInt();
    _drainBuffer();
  }

  Future<void> _drainBuffer() async {
    if (!MessageTransactionService.isAndroidNative) return;
    if (appStateSettings['smsScanning'] != true) return;
    if (await MessageTransactionService.hasSmsPermission()) {
      await MessageTransactionService.drainBufferedSms();
    }
  }

  Future<void> _openCaptureSettings() async {
    await openBottomSheet(
      context,
      PopupFramework(
        title: 'msg-capture-sources'.tr(),
        child: _CaptureSettings(
          onScanInbox: () {
            popRoute(context);
            _openScanInboxSheet();
          },
          onPasteMessage: () {
            popRoute(context);
            _openPasteMessageSheet();
          },
        ),
      ),
    );
    // The empty state depends on which sources are on
    if (mounted) setState(() {});
  }

  Future<void> _openScanInboxSheet() async {
    await openBottomSheet(
      context,
      PopupFramework(
        title: 'msg-scan-inbox'.tr(),
        subtitle: 'msg-scan-subtitle'.tr(),
        child: Column(
          children: [
            _scanRangeTile('msg-last-day'.tr(), const Duration(days: 1)),
            _scanRangeTile('msg-last-week'.tr(), const Duration(days: 7)),
            _scanRangeTile('msg-last-month'.tr(), const Duration(days: 30)),
          ],
        ),
      ),
    );
  }

  Widget _scanRangeTile(String label, Duration lookback) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Tappable(
        borderRadius: 12,
        color: getColor(context, 'lightDarkAccentHeavyLight'),
        onTap: () async {
          popRoute(context);
          await _runInboxScan(lookback, label);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(
                appStateSettings['outlinedIcons']
                    ? Icons.history_outlined
                    : Icons.history_rounded,
                size: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFont(
                  text: label,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Icon(
                appStateSettings['outlinedIcons']
                    ? Icons.chevron_right_outlined
                    : Icons.chevron_right_rounded,
                size: 20,
                color: getColor(context, 'textLight'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _runInboxScan(Duration lookback, String label) async {
    if (_isScanning) return;
    setState(() => _isScanning = true);
    final int count = await MessageTransactionService.scanSmsInbox(
      lookback: lookback,
    );
    if (!mounted) return;
    setState(() => _isScanning = false);

    if (count < 0) {
      openSnackbar(
        SnackbarMessage(
          title: 'msg-sms-denied'.tr(),
          description: 'msg-sms-denied-scan'.tr(),
          icon: appStateSettings['outlinedIcons']
              ? Icons.warning_amber_outlined
              : Icons.warning_amber_rounded,
        ),
      );
    } else if (count == 0) {
      openSnackbar(
        SnackbarMessage(
          title: 'msg-none-found'.tr(),
          description: label,
          icon: appStateSettings['outlinedIcons']
              ? Icons.inbox_outlined
              : Icons.inbox_rounded,
        ),
      );
    } else {
      openSnackbar(
        SnackbarMessage(
          title: 'msg-found-count'.tr(namedArgs: {'count': count.toString()}),
          description: 'msg-review-below'.tr(),
          icon: appStateSettings['outlinedIcons']
              ? Icons.mark_chat_read_outlined
              : Icons.mark_chat_read_rounded,
        ),
      );
    }
  }

  Future<void> _openPasteMessageSheet() async {
    final TextEditingController controller = TextEditingController();
    await openBottomSheet(
      context,
      PopupFramework(
        title: 'msg-paste-title'.tr(),
        subtitle: 'msg-paste-subtitle'.tr(),
        child: Column(
          children: [
            TextInput(
              controller: controller,
              labelText: 'msg-paste-label'.tr(),
              minLines: 3,
              maxLines: 6,
              padding: EdgeInsetsDirectional.zero,
            ),
            const SizedBox(height: 12),
            Button(
              label: 'msg-parse'.tr(),
              expandedLayout: true,
              onTap: () async {
                final String raw = controller.text.trim();
                if (raw.isEmpty) return;
                popRoute(context);
                final PendingMessageTransaction? parsed =
                    await MessageTransactionService.processIncomingMessage(
                  body: raw,
                  sender: 'Manual',
                  timestamp: DateTime.now(),
                  source: 'manual',
                  ignoreDuplicate: true,
                );
                if (parsed == null) {
                  openSnackbar(
                    SnackbarMessage(
                      title: 'msg-not-detected'.tr(),
                      description: 'msg-not-detected-description'.tr(),
                      icon: appStateSettings['outlinedIcons']
                          ? Icons.warning_amber_outlined
                          : Icons.warning_amber_rounded,
                    ),
                  );
                } else {
                  openSnackbar(
                    SnackbarMessage(
                      title: 'msg-queued'.tr(),
                      description:
                          '${parsed.title} (${parsed.isIncome ? '+' : '-'}${parsed.amount.toStringAsFixed(2)})',
                      icon: appStateSettings['outlinedIcons']
                          ? Icons.check_circle_outline
                          : Icons.check_circle_rounded,
                    ),
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTabBar() {
    return Padding(
      padding: const EdgeInsetsDirectional.only(
        start: 15,
        end: 15,
        top: 6,
        bottom: 10,
      ),
      child: ValueListenableBuilder<List<PendingMessageTransaction>>(
        valueListenable: MessageTransactionService.pendingTransactionsNotifier,
        builder: (context, pending, _) {
          return ValueListenableBuilder<List<PendingMessageTransaction>>(
            valueListenable:
                MessageTransactionService.addedTransactionsNotifier,
            builder: (context, added, _) {
              return ValueListenableBuilder<List<PendingMessageTransaction>>(
                valueListenable:
                    MessageTransactionService.dismissedTransactionsNotifier,
                builder: (context, dismissed, _) {
                  return Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: getColor(context, 'lightDarkAccentHeavyLight'),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        _tabButton(0, 'msg-tab-pending'.tr(), pending.length),
                        _tabButton(1, 'msg-tab-added'.tr(), added.length),
                        _tabButton(
                            2, 'msg-tab-dismissed'.tr(), dismissed.length),
                      ],
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }

  Widget _tabButton(int index, String label, int count) {
    final bool selected = _selectedTab == index;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Tappable(
        borderRadius: 10,
        color: selected
            ? (appStateSettings['materialYou']
                ? scheme.secondaryContainer
                : scheme.primary.withValues(alpha: 0.16))
            : Colors.transparent,
        onTap: () {
          if (_selectedTab != index) {
            setState(() => _selectedTab = index);
          }
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: TextFont(
                  text: label,
                  fontSize: 13.5,
                  fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                  textColor: selected
                      ? scheme.primary
                      : getColor(context, 'textLight'),
                  maxLines: 1,
                ),
              ),
              if (count > 0) ...[
                const SizedBox(width: 5),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? scheme.primary
                        : getColor(context, 'textLight').withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: TextFont(
                    text: count > 99 ? '99+' : '$count',
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                    textColor: selected
                        ? scheme.onPrimary
                        : getColor(context, 'textLight'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _dayHeader(String key) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 20, top: 8, bottom: 2),
      child: TextFont(
        text: key.tr(),
        fontSize: 13,
        fontWeight: FontWeight.bold,
        textColor: getColor(context, 'textLight'),
      ),
    );
  }

  Widget _buildPendingSection(bool isAndroid) {
    return ValueListenableBuilder<List<PendingMessageTransaction>>(
      valueListenable: MessageTransactionService.pendingTransactionsNotifier,
      builder: (context, pending, _) {
        final int readyCount = pending
            .where((e) => e.categoryPk != null && e.categoryPk!.isNotEmpty)
            .length;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: 20,
                end: 14,
                top: 4,
                bottom: 6,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextFont(
                      text: 'msg-pending-header'
                          .tr(namedArgs: {'count': pending.length.toString()}),
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (readyCount > 0)
                    TextButton(
                      onPressed: () async {
                        await MessageTransactionService
                            .confirmAllReadyPending();
                      },
                      child: TextFont(
                        text: 'msg-approve-ready'
                            .tr(namedArgs: {'count': readyCount.toString()}),
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        textColor: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  if (pending.isNotEmpty)
                    IconButton(
                      tooltip: 'msg-clear-pending'.tr(),
                      onPressed: () {
                        openPopup(
                          context,
                          title: 'msg-clear-pending-title'.tr(),
                          description: 'msg-clear-pending-description'.tr(
                              namedArgs: {'count': pending.length.toString()}),
                          onSubmitLabel: 'clear'.tr(),
                          onCancelLabel: 'cancel'.tr(),
                          onCancel: () => popRoute(context),
                          onSubmit: () async {
                            popRoute(context);
                            await MessageTransactionService.clearAllPending();
                          },
                        );
                      },
                      icon: Icon(
                        appStateSettings['outlinedIcons']
                            ? Icons.delete_sweep_outlined
                            : Icons.delete_sweep_rounded,
                        size: 20,
                        color: getColor(context, 'textLight'),
                      ),
                    ),
                ],
              ),
            ),
            if (pending.isEmpty) ...[
              Padding(
                padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: 15,
                  vertical: 4,
                ),
                child: StatusBox(
                  title: 'msg-all-caught-up'.tr(),
                  description: isAndroid
                      ? 'msg-empty-android'.tr()
                      : 'msg-empty-other'.tr(),
                  icon: appStateSettings['outlinedIcons']
                      ? Icons.mark_chat_read_outlined
                      : Icons.mark_chat_read_rounded,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
              if (!isAndroid ||
                  (appStateSettings['smsScanning'] != true &&
                      appStateSettings['notificationScanning'] != true))
                Center(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Button(
                      label: 'msg-set-up-capture'.tr(),
                      onTap: _openCaptureSettings,
                    ),
                  ),
                ),
            ] else
              for (final MapEntry<String, List<PendingMessageTransaction>> group
                  in groupByDay(pending, DateTime.now()).entries) ...[
                _dayHeader(group.key),
                for (final PendingMessageTransaction item in group.value)
                  _PendingTransactionCard(
                    key: ValueKey(item.id),
                    item: item,
                  ),
              ],
          ],
        );
      },
    );
  }

  Widget _buildAddedSection() {
    return ValueListenableBuilder<List<PendingMessageTransaction>>(
      valueListenable: MessageTransactionService.addedTransactionsNotifier,
      builder: (context, added, _) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: 20,
                end: 14,
                top: 4,
                bottom: 6,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextFont(
                      text: 'msg-added-header'
                          .tr(namedArgs: {'count': added.length.toString()}),
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (added.isNotEmpty)
                    IconButton(
                      tooltip: 'msg-clear-added'.tr(),
                      onPressed: () {
                        openPopup(
                          context,
                          title: 'msg-clear-added-title'.tr(),
                          description: 'msg-clear-added-description'.tr(),
                          onSubmitLabel: 'clear'.tr(),
                          onCancelLabel: 'cancel'.tr(),
                          onCancel: () => popRoute(context),
                          onSubmit: () async {
                            popRoute(context);
                            await MessageTransactionService.clearAddedHistory();
                          },
                        );
                      },
                      icon: Icon(
                        appStateSettings['outlinedIcons']
                            ? Icons.delete_sweep_outlined
                            : Icons.delete_sweep_rounded,
                        size: 20,
                        color: getColor(context, 'textLight'),
                      ),
                    ),
                ],
              ),
            ),
            if (added.isEmpty)
              Padding(
                padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: 15,
                  vertical: 4,
                ),
                child: StatusBox(
                  title: 'msg-no-added'.tr(),
                  description: 'msg-no-added-description'.tr(),
                  icon: appStateSettings['outlinedIcons']
                      ? Icons.receipt_long_outlined
                      : Icons.receipt_long_rounded,
                  color: Theme.of(context).colorScheme.primary,
                ),
              )
            else
              for (final MapEntry<String, List<PendingMessageTransaction>> group
                  in groupByDay(added, DateTime.now()).entries) ...[
                _dayHeader(group.key),
                for (final PendingMessageTransaction item in group.value)
                  _HistoryTransactionCard(
                    key: ValueKey('added-${item.id}'),
                    item: item,
                    isDismissed: false,
                  ),
              ],
          ],
        );
      },
    );
  }

  Widget _buildDismissedSection() {
    return ValueListenableBuilder<List<PendingMessageTransaction>>(
      valueListenable: MessageTransactionService.dismissedTransactionsNotifier,
      builder: (context, dismissed, _) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: 20,
                end: 14,
                top: 4,
                bottom: 6,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextFont(
                      text: 'msg-dismissed-header'.tr(
                          namedArgs: {'count': dismissed.length.toString()}),
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (dismissed.isNotEmpty)
                    IconButton(
                      tooltip: 'msg-clear-dismissed'.tr(),
                      onPressed: () {
                        openPopup(
                          context,
                          title: 'msg-clear-dismissed-title'.tr(),
                          description: 'msg-clear-dismissed-description'.tr(
                              namedArgs: {
                                'count': dismissed.length.toString()
                              }),
                          onSubmitLabel: 'clear'.tr(),
                          onCancelLabel: 'cancel'.tr(),
                          onCancel: () => popRoute(context),
                          onSubmit: () async {
                            popRoute(context);
                            await MessageTransactionService
                                .clearDismissedHistory();
                          },
                        );
                      },
                      icon: Icon(
                        appStateSettings['outlinedIcons']
                            ? Icons.delete_sweep_outlined
                            : Icons.delete_sweep_rounded,
                        size: 20,
                        color: getColor(context, 'textLight'),
                      ),
                    ),
                ],
              ),
            ),
            if (dismissed.isEmpty)
              Padding(
                padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: 15,
                  vertical: 4,
                ),
                child: StatusBox(
                  title: 'msg-no-dismissed'.tr(),
                  description: 'msg-no-dismissed-description'.tr(),
                  icon: appStateSettings['outlinedIcons']
                      ? Icons.restore_from_trash_outlined
                      : Icons.restore_from_trash_rounded,
                  color: Theme.of(context).colorScheme.primary,
                ),
              )
            else
              for (final MapEntry<String, List<PendingMessageTransaction>> group
                  in groupByDay(dismissed, DateTime.now()).entries) ...[
                _dayHeader(group.key),
                for (final PendingMessageTransaction item in group.value)
                  _HistoryTransactionCard(
                    key: ValueKey('dismissed-${item.id}'),
                    item: item,
                    isDismissed: true,
                  ),
              ],
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isAndroid = MessageTransactionService.isAndroidNative;

    return PageFramework(
      dragDownToDismiss: true,
      title: 'msg-transactions'.tr(),
      actions: [
        if (isAndroid)
          IconButton(
            tooltip: 'msg-scan-inbox'.tr(),
            onPressed: _isScanning ? null : _openScanInboxSheet,
            icon: _isScanning
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    appStateSettings['outlinedIcons']
                        ? Icons.sync_outlined
                        : Icons.sync_rounded,
                  ),
          ),
        IconButton(
          tooltip: 'msg-capture-sources'.tr(),
          onPressed: _openCaptureSettings,
          icon: Icon(
            appStateSettings['outlinedIcons']
                ? Icons.tune_outlined
                : Icons.tune_rounded,
          ),
        ),
      ],
      listWidgets: [
        _buildTabBar(),
        if (_selectedTab == 0)
          _buildPendingSection(isAndroid)
        else if (_selectedTab == 1)
          _buildAddedSection()
        else
          _buildDismissedSection(),
        const SizedBox(height: 24),
      ],
    );
  }
}

/// Splits captured messages into day sections, newest first. The keys are
/// translation keys
Map<String, List<PendingMessageTransaction>> groupByDay(
    List<PendingMessageTransaction> items, DateTime now) {
  final DateTime today = DateTime(now.year, now.month, now.day);
  final DateTime yesterday = DateTime(now.year, now.month, now.day - 1);
  final List<PendingMessageTransaction> sorted = [...items]
    ..sort((a, b) => b.date.compareTo(a.date));
  final Map<String, List<PendingMessageTransaction>> groups = {};
  for (final PendingMessageTransaction item in sorted) {
    final String key = !item.date.isBefore(today)
        ? 'today'
        : !item.date.isBefore(yesterday)
            ? 'yesterday'
            : 'msg-earlier';
    (groups[key] ??= []).add(item);
  }
  return groups;
}

class _CaptureSettings extends StatefulWidget {
  final VoidCallback onScanInbox;
  final VoidCallback onPasteMessage;

  const _CaptureSettings({
    required this.onScanInbox,
    required this.onPasteMessage,
  });

  @override
  State<_CaptureSettings> createState() => _CaptureSettingsState();
}

class _CaptureSettingsState extends State<_CaptureSettings> {
  bool? _hasSmsPermission;

  @override
  void initState() {
    super.initState();
    _loadPermission();
  }

  Future<void> _loadPermission() async {
    final bool granted = await MessageTransactionService.hasSmsPermission();
    if (mounted) setState(() => _hasSmsPermission = granted);
  }

  // Returning false leaves the switch where it was
  Future<bool> _toggleSmsScanning(bool value) async {
    if (value && !await MessageTransactionService.requestSmsPermission()) {
      openSnackbar(
        SnackbarMessage(
          title: 'msg-sms-required'.tr(),
          description: 'msg-sms-required-description'.tr(),
          icon: appStateSettings['outlinedIcons']
              ? Icons.warning_amber_outlined
              : Icons.warning_amber_rounded,
        ),
      );
      return false;
    }
    if (value && mounted) setState(() => _hasSmsPermission = true);
    await updateSettings('smsScanning', value, updateGlobalState: false);
    await MessageTransactionService.setSmsCaptureEnabled(value);
    if (value) await MessageTransactionService.drainBufferedSms();
    return true;
  }

  void _editMailSenders() {
    openBottomSheet(
      context,
      popupWithKeyboard: true,
      PopupFramework(
        title: 'msg-mail-senders'.tr(),
        subtitle: 'msg-mail-senders-hint'.tr(),
        child: SelectText(
          buttonLabel: 'save'.tr(),
          setSelectedText: (_) {},
          selectedText: appStateSettings['mailBankSenders']?.toString() ?? '',
          placeholder: 'msg-mail-senders-example'.tr(),
          nextWithInput: (text) => updateSettings(
              'mailBankSenders', text.trim(),
              updateGlobalState: false),
        ),
      ),
    );
  }

  Future<bool> _toggleNotificationScanning(bool value) async {
    if (value && !await requestReadNotificationPermission()) return false;
    await updateSettings('notificationScanning', value,
        updateGlobalState: false);
    if (value) {
      await initNotificationScanning();
    } else {
      notificationListenerSubscription?.cancel();
      await MessageTransactionService.setMailCaptureEnabled(false);
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final bool isAndroid = MessageTransactionService.isAndroidNative;
    return Column(
      children: [
        // Built once the permission is known so the switch starts correct
        if (isAndroid && _hasSmsPermission != null)
          SettingsContainerSwitch(
            title: 'msg-sms-capture'.tr(),
            description: 'msg-sms-capture-description'.tr(),
            initialValue:
                appStateSettings['smsScanning'] == true && _hasSmsPermission!,
            icon: appStateSettings['outlinedIcons']
                ? Icons.sms_outlined
                : Icons.sms_rounded,
            onSwitched: _toggleSmsScanning,
          ),
        if (isAndroid) ...[
          SettingsContainerSwitch(
            title: 'msg-notification-capture'.tr(),
            description: 'msg-notification-capture-description'.tr(),
            initialValue: appStateSettings['notificationScanning'] == true,
            icon: appStateSettings['outlinedIcons']
                ? Icons.notifications_active_outlined
                : Icons.notifications_active_rounded,
            onSwitched: _toggleNotificationScanning,
          ),
          SettingsContainer(
            title: 'msg-mail-senders'.tr(),
            description: 'msg-mail-senders-description'.tr(),
            icon: appStateSettings['outlinedIcons']
                ? Icons.mail_outlined
                : Icons.mail_rounded,
            onTap: _editMailSenders,
          ),
          SettingsContainer(
            title: 'msg-scan-inbox'.tr(),
            description: 'msg-scan-description'.tr(),
            icon: appStateSettings['outlinedIcons']
                ? Icons.manage_search_outlined
                : Icons.manage_search_rounded,
            onTap: widget.onScanInbox,
          ),
        ],
        SettingsContainer(
          title: 'msg-paste-title'.tr(),
          description: 'msg-paste-description'.tr(),
          icon: appStateSettings['outlinedIcons']
              ? Icons.content_paste_outlined
              : Icons.content_paste_rounded,
          onTap: widget.onPasteMessage,
        ),
        if (isAndroid)
          SettingsContainerOpenPage(
            title: 'msg-templates'.tr(),
            description: 'msg-templates-description'.tr(),
            openPage: const AutoTransactionsPageNotifications(),
            icon: appStateSettings['outlinedIcons']
                ? Icons.rule_outlined
                : Icons.rule_rounded,
          ),
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 10, vertical: 10),
          child: TextFont(
            text: 'msg-tip'.tr(),
            fontSize: 12.5,
            maxLines: 6,
            textColor: getColor(context, 'textLight'),
          ),
        ),
      ],
    );
  }
}

class _PendingTransactionCard extends StatefulWidget {
  final PendingMessageTransaction item;

  const _PendingTransactionCard({
    Key? key,
    required this.item,
  }) : super(key: key);

  @override
  State<_PendingTransactionCard> createState() =>
      _PendingTransactionCardState();
}

class _PendingTransactionCardState extends State<_PendingTransactionCard> {
  bool _showRaw = false;
  bool _saving = false;
  TransactionCategory? _category;
  String? _loadedCategoryPk;

  @override
  void initState() {
    super.initState();
    _loadCategory();
  }

  @override
  void didUpdateWidget(covariant _PendingTransactionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.categoryPk != widget.item.categoryPk) {
      _loadCategory();
    }
  }

  Future<void> _loadCategory() async {
    final String? pk = widget.item.categoryPk;
    if (pk == _loadedCategoryPk) return;
    _loadedCategoryPk = pk;
    if (pk == null || pk.isEmpty || pk == '-1') {
      if (mounted) setState(() => _category = null);
      return;
    }
    final TransactionCategory? cat =
        await database.getCategoryInstanceOrNull(pk);
    if (mounted) setState(() => _category = cat);
  }

  Future<void> _pickCategory() async {
    final MainAndSubcategory picked = await selectCategorySequence(
      context,
      selectedCategory: _category,
      setSelectedCategory: (_) {},
      selectedSubCategory: null,
      setSelectedSubCategory: (_) {},
      selectedIncomeInitial: widget.item.isIncome,
      allowReorder: false,
      subtitle: widget.item.title,
    );
    if (picked.main != null) {
      await MessageTransactionService.updatePendingItem(
        widget.item.copyWith(
          categoryPk: picked.main!.categoryPk,
          subCategoryPk: picked.sub?.categoryPk,
          clearSubCategory: picked.sub == null,
        ),
      );
    }
  }

  Future<void> _pickWallet() async {
    final AllWallets allWallets =
        Provider.of<AllWallets>(context, listen: false);
    final TransactionWallet? currentWallet =
        allWallets.indexedByPk[widget.item.walletPk];
    final TransactionWallet? picked = await selectWalletPopup(
      context,
      selectedWallet: currentWallet,
      allowEditWallet: true,
      allowDeleteWallet: false,
    );
    if (picked != null) {
      await MessageTransactionService.updatePendingItem(
        widget.item.copyWith(walletPk: picked.walletPk),
      );
    }
  }

  Future<void> _editInFullPage() async {
    final AllWallets allWallets =
        Provider.of<AllWallets>(context, listen: false);
    final TransactionWallet? wallet =
        allWallets.indexedByPk[widget.item.walletPk];
    final TransactionCategory? subCategory = widget.item.subCategoryPk == null
        ? null
        : await database.getCategoryInstanceOrNull(widget.item.subCategoryPk!);
    if (!mounted) return;
    await pushRoute(
      context,
      AddTransactionPage(
        routesToPopAfterDelete: RoutesToPopAfterDelete.None,
        selectedAmount: widget.item.amount,
        selectedIncome: widget.item.isIncome,
        selectedTitle: widget.item.title,
        selectedCategory: _category,
        selectedSubCategory: subCategory,
        selectedWallet: wallet,
        selectedDate: widget.item.date,
        selectedNotes: widget.item.rawMessage,
        startInitialAddTransactionSequence: false,
        onTransactionAdded: () {
          MessageTransactionService.recordAddedFromManualEdit(widget.item);
        },
      ),
    );
  }

  Future<void> _dismissItem() async {
    final PendingMessageTransaction item = widget.item;
    await MessageTransactionService.dismissPendingTransaction(item.id);
    _showUndo(
      'msg-dismissed-item'.tr(namedArgs: {'title': item.title}),
      () => MessageTransactionService.restoreDismissedTransaction(item.id),
    );
  }

  void _showUndo(String title, VoidCallback onUndo) {
    openSnackbar(
      SnackbarMessage(
        title: title,
        description: 'msg-tap-to-undo'.tr(),
        icon: appStateSettings['outlinedIcons']
            ? Icons.undo_outlined
            : Icons.undo_rounded,
        timeout: const Duration(seconds: 6),
        onTap: onUndo,
      ),
    );
  }

  Widget _swipeBackground({
    required Color color,
    required IconData icon,
    required String label,
    required AlignmentGeometry alignment,
  }) {
    return Container(
      alignment: alignment,
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 24),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(15),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 8),
          TextFont(
            text: label,
            fontSize: 14,
            fontWeight: FontWeight.bold,
            textColor: color,
          ),
        ],
      ),
    );
  }

  Future<void> _confirmItem() async {
    if (_saving) return;
    final PendingMessageTransaction item = widget.item;
    TransactionCategory? category = _category;
    TransactionCategory? subCategory;
    if (category == null) {
      final MainAndSubcategory picked = await selectCategorySequence(
        context,
        selectedCategory: null,
        setSelectedCategory: (_) {},
        selectedSubCategory: null,
        setSelectedSubCategory: (_) {},
        selectedIncomeInitial: widget.item.isIncome,
        allowReorder: false,
        subtitle: widget.item.title,
      );
      if (picked.main == null) return;
      category = picked.main;
      subCategory = picked.sub;
    }

    if (!mounted) return;
    setState(() => _saving = true);
    final Transaction? added =
        await MessageTransactionService.confirmPendingTransaction(
      item,
      categoryOverride: category,
      subCategoryOverride: subCategory,
      showSnackbar: false,
    );
    if (mounted) setState(() => _saving = false);
    if (added != null) {
      _showUndo(
        'msg-added-item'.tr(namedArgs: {'title': item.title}),
        () => MessageTransactionService.undoAdd(item.id),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final AllWallets allWallets = Provider.of<AllWallets>(context);
    final TransactionWallet? wallet =
        allWallets.indexedByPk[widget.item.walletPk] ??
            allWallets.indexedByPk[appStateSettings['selectedWalletPk']];
    final Color amountColor = widget.item.isIncome
        ? getColor(context, 'incomeAmount')
        : getColor(context, 'expenseAmount');
    final String formattedAmount = convertToMoney(
      allWallets,
      widget.item.amount,
      currencyKey: wallet?.currency ?? widget.item.currencyCode,
    );
    final String sourceLabel = widget.item.source == 'sms'
        ? 'SMS'
        : widget.item.source == 'notification'
            ? 'msg-source-notification'.tr()
            : widget.item.source == 'mail'
                ? 'msg-source-mail'.tr()
                : 'msg-source-manual'.tr();
    final String dateLabel =
        '${getWordedDateShort(widget.item.date)} • ${DateFormat.jm().format(widget.item.date)}';

    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: 15,
        vertical: 5,
      ),
      child: Dismissible(
        key: ValueKey('swipe-${widget.item.id}'),
        // The card leaves the list when the queue changes, not from the swipe,
        // so cancelling the category picker keeps it in place
        confirmDismiss: (DismissDirection direction) async {
          if (direction == DismissDirection.startToEnd) {
            _confirmItem();
          } else {
            _dismissItem();
          }
          return false;
        },
        background: _swipeBackground(
          color: getColor(context, 'incomeAmount'),
          icon: Icons.check_rounded,
          label: 'add'.tr(),
          alignment: AlignmentDirectional.centerStart,
        ),
        secondaryBackground: _swipeBackground(
          color: getColor(context, 'expenseAmount'),
          icon: Icons.close_rounded,
          label: 'msg-dismiss'.tr(),
          alignment: AlignmentDirectional.centerEnd,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: getColor(context, 'lightDarkAccentHeavyLight'),
            borderRadius: BorderRadius.circular(15),
          ),
          padding: const EdgeInsetsDirectional.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GestureDetector(
                    onTap: _pickCategory,
                    child: _category != null
                        ? CategoryIcon(
                            category: _category,
                            size: 24,
                            sizePadding: 18,
                            borderRadius: 12,
                            canEditByLongPress: false,
                          )
                        : Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: amountColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              widget.item.isIncome
                                  ? Icons.arrow_downward_rounded
                                  : Icons.arrow_upward_rounded,
                              color: amountColor,
                              size: 22,
                            ),
                          ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextFont(
                          text: widget.item.title,
                          fontSize: 15.5,
                          fontWeight: FontWeight.bold,
                          maxLines: 1,
                        ),
                        const SizedBox(height: 2),
                        TextFont(
                          text: widget.item.accountLast4 != null
                              ? '$sourceLabel • ••${widget.item.accountLast4} • $dateLabel'
                              : '$sourceLabel • $dateLabel',
                          fontSize: 12,
                          textColor: getColor(context, 'textLight'),
                          maxLines: 2,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextFont(
                    text: '${widget.item.isIncome ? '+' : '-'}$formattedAmount',
                    fontSize: 15.5,
                    fontWeight: FontWeight.bold,
                    textColor: amountColor,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _chip(
                    label: _category?.name ?? 'msg-pick-category'.tr(),
                    icon: appStateSettings['outlinedIcons']
                        ? Icons.category_outlined
                        : Icons.category_rounded,
                    highlight: _category == null,
                    onTap: _pickCategory,
                  ),
                  _chip(
                    label: wallet?.name ?? 'msg-account'.tr(),
                    icon: appStateSettings['outlinedIcons']
                        ? Icons.account_balance_wallet_outlined
                        : Icons.account_balance_wallet_rounded,
                    onTap: _pickWallet,
                  ),
                  _chip(
                    label: _showRaw ? 'msg-hide'.tr() : 'msg-view'.tr(),
                    icon: _showRaw
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    onTap: () => setState(() => _showRaw = !_showRaw),
                  ),
                ],
              ),
              if (_showRaw) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest
                        .withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: SelectableText(
                    widget.item.rawMessage,
                    style: TextStyle(
                      fontSize: 12,
                      color: getColor(context, 'textLight'),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  TextButton(
                    onPressed: _dismissItem,
                    child: TextFont(
                      text: 'msg-dismiss'.tr(),
                      fontSize: 13.5,
                      textColor: getColor(context, 'textLight'),
                    ),
                  ),
                  TextButton(
                    onPressed: _editInFullPage,
                    child: TextFont(
                      text: 'edit'.tr(),
                      fontSize: 13.5,
                      textColor: getColor(context, 'textLight'),
                    ),
                  ),
                  const Spacer(),
                  Button(
                    label: _saving ? '...' : 'add'.tr(),
                    padding: const EdgeInsetsDirectional.symmetric(
                      horizontal: 30,
                      vertical: 11,
                    ),
                    color: Theme.of(context).colorScheme.primary,
                    textColor: Theme.of(context).colorScheme.onPrimary,
                    onTap: _confirmItem,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chip({
    required String label,
    required IconData icon,
    required VoidCallback onTap,
    bool highlight = false,
  }) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Tappable(
      borderRadius: 10,
      color: highlight
          ? scheme.errorContainer.withValues(alpha: 0.75)
          : scheme.surface.withValues(alpha: 0.7),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: highlight
                  ? scheme.onErrorContainer
                  : getColor(context, 'textLight'),
            ),
            const SizedBox(width: 5),
            TextFont(
              text: label,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              textColor: highlight
                  ? scheme.onErrorContainer
                  : getColor(context, 'black'),
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryTransactionCard extends StatefulWidget {
  final PendingMessageTransaction item;
  final bool isDismissed;

  const _HistoryTransactionCard({
    Key? key,
    required this.item,
    required this.isDismissed,
  }) : super(key: key);

  @override
  State<_HistoryTransactionCard> createState() =>
      _HistoryTransactionCardState();
}

class _HistoryTransactionCardState extends State<_HistoryTransactionCard> {
  bool _showRaw = false;
  TransactionCategory? _category;

  @override
  void initState() {
    super.initState();
    _loadCategory();
  }

  Future<void> _loadCategory() async {
    final String? pk = widget.item.categoryPk;
    if (pk == null || pk.isEmpty || pk == '-1') return;
    final TransactionCategory? cat =
        await database.getCategoryInstanceOrNull(pk);
    if (mounted) setState(() => _category = cat);
  }

  Future<void> _openLinkedTransaction() async {
    final String? txPk = widget.item.transactionPk;
    if (txPk == null || txPk.isEmpty || txPk == '-1') return;
    try {
      final Transaction tx = await database.getTransactionFromPk(txPk);
      if (!mounted) return;
      await pushRoute(
        context,
        AddTransactionPage(
          transaction: tx,
          routesToPopAfterDelete: RoutesToPopAfterDelete.One,
        ),
      );
    } catch (_) {
      openSnackbar(
        SnackbarMessage(
          title: 'msg-not-found'.tr(),
          description: 'msg-not-found-description'.tr(),
          icon: appStateSettings['outlinedIcons']
              ? Icons.info_outline
              : Icons.info_rounded,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final AllWallets allWallets = Provider.of<AllWallets>(context);
    final TransactionWallet? wallet =
        allWallets.indexedByPk[widget.item.walletPk];
    final Color amountColor = widget.item.isIncome
        ? getColor(context, 'incomeAmount')
        : getColor(context, 'expenseAmount');
    final String formattedAmount = convertToMoney(
      allWallets,
      widget.item.amount,
      currencyKey: wallet?.currency ?? widget.item.currencyCode,
    );
    final String sourceLabel = widget.item.source == 'sms'
        ? 'SMS'
        : widget.item.source == 'notification'
            ? 'msg-source-notification'.tr()
            : widget.item.source == 'mail'
                ? 'msg-source-mail'.tr()
                : 'msg-source-manual'.tr();
    final String dateLabel =
        '${getWordedDateShort(widget.item.date)} • ${DateFormat.jm().format(widget.item.date)}';

    final List<String> metaParts = [sourceLabel];
    if (widget.item.accountLast4 != null &&
        widget.item.accountLast4!.isNotEmpty) {
      metaParts.add('••${widget.item.accountLast4}');
    }
    if (widget.item.referenceId != null &&
        widget.item.referenceId!.isNotEmpty) {
      metaParts.add('Ref: ${widget.item.referenceId}');
    }
    metaParts.add(dateLabel);

    final bool hasLinkedTx = !widget.isDismissed &&
        widget.item.transactionPk != null &&
        widget.item.transactionPk!.isNotEmpty;

    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: 15,
        vertical: 5,
      ),
      child: Tappable(
        borderRadius: 15,
        color: getColor(context, 'lightDarkAccentHeavyLight'),
        onTap: hasLinkedTx ? _openLinkedTransaction : null,
        child: Padding(
          padding: const EdgeInsetsDirectional.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _category != null
                      ? CategoryIcon(
                          category: _category,
                          size: 22,
                          sizePadding: 16,
                          borderRadius: 11,
                          canEditByLongPress: false,
                        )
                      : Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: amountColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Icon(
                            widget.item.source == 'sms'
                                ? (appStateSettings['outlinedIcons']
                                    ? Icons.sms_outlined
                                    : Icons.sms_rounded)
                                : (appStateSettings['outlinedIcons']
                                    ? Icons.notifications_outlined
                                    : Icons.notifications_rounded),
                            color: amountColor,
                            size: 19,
                          ),
                        ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextFont(
                          text: widget.item.title,
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          maxLines: 1,
                        ),
                        const SizedBox(height: 2),
                        TextFont(
                          text: metaParts.join(' • '),
                          fontSize: 12,
                          textColor: getColor(context, 'textLight'),
                          maxLines: 2,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextFont(
                    text: '${widget.item.isIncome ? '+' : '-'}$formattedAmount',
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    textColor: widget.isDismissed
                        ? getColor(context, 'textLight')
                        : amountColor,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (widget.item.sender != null &&
                      widget.item.sender!.isNotEmpty)
                    _metaChip(widget.item.sender!, Icons.person_outline),
                  if (wallet != null)
                    _metaChip(
                      wallet.name,
                      appStateSettings['outlinedIcons']
                          ? Icons.account_balance_wallet_outlined
                          : Icons.account_balance_wallet_rounded,
                    ),
                  Tappable(
                    borderRadius: 10,
                    color: Theme.of(context)
                        .colorScheme
                        .surface
                        .withValues(alpha: 0.7),
                    onTap: () => setState(() => _showRaw = !_showRaw),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _showRaw
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                            size: 14,
                            color: getColor(context, 'textLight'),
                          ),
                          const SizedBox(width: 4),
                          TextFont(
                            text: _showRaw ? 'msg-hide'.tr() : 'msg-view'.tr(),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              if (_showRaw) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest
                        .withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: SelectableText(
                    widget.item.rawMessage,
                    style: TextStyle(
                      fontSize: 12,
                      color: getColor(context, 'textLight'),
                    ),
                  ),
                ),
              ],
              if (widget.isDismissed) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Button(
                        label: 'delete'.tr(),
                        color: Colors.transparent,
                        textColor: getColor(context, 'textLight'),
                        onTap: () async {
                          await MessageTransactionService
                              .removeDismissedTransaction(widget.item.id);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Button(
                        label: 'restore'.tr(),
                        color: Theme.of(context).colorScheme.secondaryContainer,
                        textColor:
                            Theme.of(context).colorScheme.onSecondaryContainer,
                        onTap: () async {
                          await MessageTransactionService
                              .restoreDismissedTransaction(widget.item.id);
                        },
                      ),
                    ),
                  ],
                ),
              ] else if (hasLinkedTx) ...[
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextFont(
                      text: 'msg-open-transaction'.tr(),
                      fontSize: 11.5,
                      textColor: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 16,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _metaChip(String label, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: getColor(context, 'textLight')),
          const SizedBox(width: 4),
          TextFont(
            text: label,
            fontSize: 11.5,
            textColor: getColor(context, 'textLight'),
            fontWeight: FontWeight.w500,
          ),
        ],
      ),
    );
  }
}

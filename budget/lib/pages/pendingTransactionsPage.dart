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
                      color: accent.withOpacity(0.15),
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
                          text:
                              '${pending.length} pending transaction${pending.length == 1 ? '' : 's'}',
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                        TextFont(
                          text: 'Tap to review and add from messages',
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
              ? 'Message transactions ($count pending)'
              : 'Message transactions',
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
  bool _smsEnabled = false;
  bool _notifEnabled = false;
  bool _hasSmsPermission = false;
  late int _selectedTab; // 0 = Pending, 1 = Added, 2 = Dismissed

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTabIndex.clamp(0, 2);
    _smsEnabled = appStateSettings['smsScanning'] == true;
    _notifEnabled = appStateSettings['notificationScanning'] == true;
    _refreshPermissionsAndBuffer();
  }

  Future<void> _refreshPermissionsAndBuffer() async {
    if (!MessageTransactionService.isAndroidNative) return;
    final bool granted = await MessageTransactionService.hasSmsPermission();
    if (mounted) {
      setState(() {
        _hasSmsPermission = granted;
      });
    }
    if (_smsEnabled && granted) {
      await MessageTransactionService.drainBufferedSms();
    }
  }

  Future<void> _toggleSmsScanning(bool value) async {
    if (value) {
      final bool granted =
          await MessageTransactionService.requestSmsPermission();
      if (!granted) {
        if (mounted) {
          setState(() {
            _smsEnabled = false;
            _hasSmsPermission = false;
          });
        }
        await updateSettings('smsScanning', false, updateGlobalState: false);
        await MessageTransactionService.setSmsCaptureEnabled(false);
        openSnackbar(
          SnackbarMessage(
            title: 'SMS permission required',
            description: 'Allow SMS access to detect bank and UPI messages.',
            icon: appStateSettings['outlinedIcons']
                ? Icons.warning_amber_outlined
                : Icons.warning_amber_rounded,
          ),
        );
        return;
      }
      if (mounted) {
        setState(() {
          _smsEnabled = true;
          _hasSmsPermission = true;
        });
      }
      await updateSettings('smsScanning', true, updateGlobalState: false);
      await MessageTransactionService.setSmsCaptureEnabled(true);
      await MessageTransactionService.drainBufferedSms();
    } else {
      if (mounted) {
        setState(() {
          _smsEnabled = false;
        });
      }
      await updateSettings('smsScanning', false, updateGlobalState: false);
      await MessageTransactionService.setSmsCaptureEnabled(false);
    }
  }

  Future<void> _toggleNotificationScanning(bool value) async {
    if (value) {
      final bool status = await requestReadNotificationPermission();
      if (!status) {
        if (mounted) setState(() => _notifEnabled = false);
        await updateSettings('notificationScanning', false,
            updateGlobalState: false);
        return;
      }
      if (mounted) setState(() => _notifEnabled = true);
      await updateSettings('notificationScanning', true,
          updateGlobalState: false);
      await initNotificationScanning();
    } else {
      if (mounted) setState(() => _notifEnabled = false);
      await updateSettings('notificationScanning', false,
          updateGlobalState: false);
      notificationListenerSubscription?.cancel();
    }
  }

  Future<void> _openScanInboxSheet() async {
    await openBottomSheet(
      context,
      PopupFramework(
        title: 'Scan SMS Inbox',
        subtitle:
            'Look for bank, card, and UPI transaction messages and add them to the review queue.',
        child: Column(
          children: [
            _scanRangeTile('Last 24 hours', const Duration(days: 1)),
            _scanRangeTile('Last 7 days', const Duration(days: 7)),
            _scanRangeTile('Last 30 days', const Duration(days: 30)),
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
          title: 'SMS permission denied',
          description: 'Grant SMS read permission to scan past messages.',
          icon: appStateSettings['outlinedIcons']
              ? Icons.warning_amber_outlined
              : Icons.warning_amber_rounded,
        ),
      );
    } else if (count == 0) {
      openSnackbar(
        SnackbarMessage(
          title: 'No new transactions found',
          description: 'Checked SMS messages from ${label.toLowerCase()}.',
          icon: appStateSettings['outlinedIcons']
              ? Icons.inbox_outlined
              : Icons.inbox_rounded,
        ),
      );
    } else {
      openSnackbar(
        SnackbarMessage(
          title: 'Found $count transaction${count == 1 ? '' : 's'}',
          description: 'Review and confirm them below.',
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
        title: 'Parse a Message',
        subtitle:
            'Paste any bank SMS or payment notification to test parsing and add it to the review queue.',
        child: Column(
          children: [
            TextInput(
              controller: controller,
              labelText: 'Paste SMS or notification text',
              minLines: 3,
              maxLines: 6,
              padding: EdgeInsetsDirectional.zero,
            ),
            const SizedBox(height: 12),
            Button(
              label: 'Parse & Queue',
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
                      title: 'Could not detect transaction',
                      description:
                          'Make sure the message includes an amount and debit/credit wording.',
                      icon: appStateSettings['outlinedIcons']
                          ? Icons.warning_amber_outlined
                          : Icons.warning_amber_rounded,
                    ),
                  );
                } else {
                  openSnackbar(
                    SnackbarMessage(
                      title: 'Added to review queue',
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
                        _tabButton(0, 'Pending', pending.length),
                        _tabButton(1, 'Added', added.length),
                        _tabButton(2, 'Dismissed', dismissed.length),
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
                : scheme.primary.withOpacity(0.16))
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
                        : getColor(context, 'textLight').withOpacity(0.2),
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
                      text: 'Pending Review (${pending.length})',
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
                        text: 'Approve Ready ($readyCount)',
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        textColor: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  if (pending.isNotEmpty)
                    IconButton(
                      tooltip: 'Clear all pending',
                      onPressed: () {
                        openPopup(
                          context,
                          title: 'Clear pending queue?',
                          description:
                              'All ${pending.length} pending items will be moved to Dismissed.',
                          onSubmitLabel: 'Clear',
                          onCancelLabel: 'Cancel',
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
            if (pending.isEmpty)
              Padding(
                padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: 15,
                  vertical: 4,
                ),
                child: StatusBox(
                  title: 'All caught up',
                  description: isAndroid
                      ? 'Detected bank/UPI SMS and notification transactions will appear here for you to confirm.'
                      : 'Use "Paste / Test a Message" below to test message parsing on this platform.',
                  icon: appStateSettings['outlinedIcons']
                      ? Icons.mark_chat_read_outlined
                      : Icons.mark_chat_read_rounded,
                  color: Theme.of(context).colorScheme.primary,
                ),
              )
            else
              for (final PendingMessageTransaction item in pending)
                _PendingTransactionCard(
                  key: ValueKey(item.id),
                  item: item,
                ),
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
                      text: 'Added Transactions (${added.length})',
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (added.isNotEmpty)
                    IconButton(
                      tooltip: 'Clear added history',
                      onPressed: () {
                        openPopup(
                          context,
                          title: 'Clear added history?',
                          description:
                              'This only clears the inbox log. Your transactions in Cashew will not be deleted.',
                          onSubmitLabel: 'Clear',
                          onCancelLabel: 'Cancel',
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
                  title: 'No added captures yet',
                  description:
                      'Transactions you approve from SMS or notifications will appear here with their source details and raw message.',
                  icon: appStateSettings['outlinedIcons']
                      ? Icons.receipt_long_outlined
                      : Icons.receipt_long_rounded,
                  color: Theme.of(context).colorScheme.primary,
                ),
              )
            else
              for (final PendingMessageTransaction item in added)
                _HistoryTransactionCard(
                  key: ValueKey('added-${item.id}'),
                  item: item,
                  isDismissed: false,
                ),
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
                      text: 'Dismissed (${dismissed.length})',
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (dismissed.isNotEmpty)
                    IconButton(
                      tooltip: 'Clear dismissed history',
                      onPressed: () {
                        openPopup(
                          context,
                          title: 'Clear dismissed items?',
                          description:
                              'All ${dismissed.length} dismissed items will be permanently removed from this list.',
                          onSubmitLabel: 'Clear',
                          onCancelLabel: 'Cancel',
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
                  title: 'No dismissed messages',
                  description:
                      'Skipped messages stay here so you can restore them if needed.',
                  icon: appStateSettings['outlinedIcons']
                      ? Icons.restore_from_trash_outlined
                      : Icons.restore_from_trash_rounded,
                  color: Theme.of(context).colorScheme.primary,
                ),
              )
            else
              for (final PendingMessageTransaction item in dismissed)
                _HistoryTransactionCard(
                  key: ValueKey('dismissed-${item.id}'),
                  item: item,
                  isDismissed: true,
                ),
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
      title: 'Message Transactions',
      actions: [
        if (isAndroid)
          IconButton(
            tooltip: 'Scan SMS Inbox',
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
      ],
      listWidgets: [
        _buildTabBar(),
        if (_selectedTab == 0)
          _buildPendingSection(isAndroid)
        else if (_selectedTab == 1)
          _buildAddedSection()
        else
          _buildDismissedSection(),
        const SizedBox(height: 16),
        if (_selectedTab == 0) ...[
        Padding(
          padding: const EdgeInsetsDirectional.only(
            start: 20,
            end: 20,
            bottom: 4,
          ),
          child: TextFont(
            text: 'Capture Sources',
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
        if (isAndroid) ...[
          SettingsContainerSwitch(
            title: 'SMS Auto-Capture',
            description: _smsEnabled && !_hasSmsPermission
                ? 'Permission needed. Tap to allow reading bank & UPI SMS.'
                : 'Listen for incoming bank/UPI SMS in the background and queue them here for review.',
            initialValue: _smsEnabled && _hasSmsPermission,
            icon: appStateSettings['outlinedIcons']
                ? Icons.sms_outlined
                : Icons.sms_rounded,
            onSwitched: _toggleSmsScanning,
          ),
          SettingsContainerSwitch(
            title: 'Notification Listener',
            description:
                'Capture payment notifications from Google Pay, PhonePe, Paytm, banks, and messaging apps.',
            initialValue: _notifEnabled,
            icon: appStateSettings['outlinedIcons']
                ? Icons.notifications_active_outlined
                : Icons.notifications_active_rounded,
            onSwitched: _toggleNotificationScanning,
          ),
          SettingsContainer(
            title: 'Scan SMS Inbox',
            description: _isScanning
                ? 'Scanning recent messages...'
                : 'Import transactions from past SMS messages (last 1, 7, or 30 days).',
            icon: appStateSettings['outlinedIcons']
                ? Icons.manage_search_outlined
                : Icons.manage_search_rounded,
            onTap: _isScanning ? null : _openScanInboxSheet,
          ),
        ],
        SettingsContainer(
          title: 'Paste / Test a Message',
          description:
              'Test how Cashew parses any SMS or payment alert and queue it for review.',
          icon: appStateSettings['outlinedIcons']
              ? Icons.content_paste_outlined
              : Icons.content_paste_rounded,
          onTap: _openPasteMessageSheet,
        ),
        if (isAndroid)
          SettingsContainerOpenPage(
            title: 'Custom Notification Templates',
            description:
                'Add custom before/after matching rules for specific apps or banks.',
            openPage: const AutoTransactionsPageNotifications(),
            icon: appStateSettings['outlinedIcons']
                ? Icons.tune_outlined
                : Icons.tune_rounded,
          ),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 20),
          child: TextFont(
            text:
                'Tip: Add the last 4 digits of a bank account or card to a Cashew account name (e.g. "HDFC 1234") to auto-select it. '
                'Every transaction you confirm also teaches Cashew its merchant category for future messages.',
            fontSize: 12.5,
            maxLines: 6,
            textColor: getColor(context, 'textLight'),
          ),
        ),
        ],
        const SizedBox(height: 24),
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

  Future<void> _confirmItem() async {
    if (_saving) return;
    TransactionCategory? category = _category;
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
    }

    setState(() => _saving = true);
    await MessageTransactionService.confirmPendingTransaction(
      widget.item,
      categoryOverride: category,
    );
    if (mounted) setState(() => _saving = false);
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
            ? 'Notification'
            : 'Manual';
    final String dateLabel =
        '${getWordedDateShort(widget.item.date)} • ${DateFormat.jm().format(widget.item.date)}';

    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: 15,
        vertical: 5,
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
                            color: amountColor.withOpacity(0.14),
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
                  label: _category?.name ?? 'Pick category',
                  icon: appStateSettings['outlinedIcons']
                      ? Icons.category_outlined
                      : Icons.category_rounded,
                  highlight: _category == null,
                  onTap: _pickCategory,
                ),
                _chip(
                  label: wallet?.name ?? 'Account',
                  icon: appStateSettings['outlinedIcons']
                      ? Icons.account_balance_wallet_outlined
                      : Icons.account_balance_wallet_rounded,
                  onTap: _pickWallet,
                ),
                _chip(
                  label: _showRaw ? 'Hide message' : 'View message',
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
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Button(
                    label: 'Dismiss',
                    color: Colors.transparent,
                    textColor: getColor(context, 'textLight'),
                    onTap: () async {
                      await MessageTransactionService.dismissPendingTransaction(
                          widget.item.id);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Button(
                    label: 'Edit',
                    color: Theme.of(context).colorScheme.secondaryContainer,
                    textColor:
                        Theme.of(context).colorScheme.onSecondaryContainer,
                    onTap: _editInFullPage,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Button(
                    label: _saving ? '...' : 'Add',
                    color: Theme.of(context).colorScheme.primary,
                    textColor: Theme.of(context).colorScheme.onPrimary,
                    onTap: _confirmItem,
                  ),
                ),
              ],
            ),
          ],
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
          ? scheme.errorContainer.withOpacity(0.75)
          : scheme.surface.withOpacity(0.7),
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
          title: 'Transaction not found',
          description: 'It may have been deleted from Cashew.',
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
            ? 'Notification'
            : 'Manual';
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
                            color: amountColor.withOpacity(0.14),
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
                        .withOpacity(0.7),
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
                            text: _showRaw ? 'Hide message' : 'View message',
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
                        .surfaceVariant
                        .withOpacity(0.5),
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
                        label: 'Delete',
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
                        label: 'Restore',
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
                      text: 'Tap to open transaction',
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
        color: Theme.of(context).colorScheme.surface.withOpacity(0.55),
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

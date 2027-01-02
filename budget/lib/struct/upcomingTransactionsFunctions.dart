import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/pages/editWalletsPage.dart';
import 'package:budget/pages/objectivesListPage.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/struct/initializeNotifications.dart';
import 'package:budget/widgets/navigationFramework.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/selectAmount.dart';
import 'package:budget/widgets/selectedTransactionsAppBar.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:budget/widgets/util/showDatePicker.dart';
import 'package:budget/widgets/transactionEntry/transactionLabel.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:provider/provider.dart';

Future<bool> isGoalReached(AllWallets allWallets, Objective goal) async {
  // The total is in the primary currency
  final double total = await database.getTotalTowardsObjective(
          allWallets, goal.objectivePk, goal.type) ??
      0;
  final double goalAmount = goal.amount *
      amountRatioToPrimaryCurrencyGivenPk(allWallets, goal.walletFk);
  // Spending is negative
  return (goal.income ? total : -total) >= goalAmount;
}

Future<bool> isLoanRepaid(AllWallets allWallets, Objective loan) async {
  // These only track who owes who, there is no total to repay
  if (getIsDifferenceOnlyLoan(loan)) return false;
  // Lent money is negative and borrowed money is positive
  final double offset = loan.amount *
      (loan.income ? -1 : 1) *
      amountRatioToPrimaryCurrencyGivenPk(allWallets, loan.walletFk);
  final double loanAmount =
      (await database.watchTotalAmountObjectiveLoan(allWallets, loan).first ??
              0) +
          offset;
  // Nothing was lent or borrowed yet
  if (loanAmount == 0) return false;
  final double remaining = (await database.getTotalTowardsObjective(
              allWallets, loan.objectivePk, loan.type) ??
          0) +
      offset;
  // Adding up decimals can leave a tiny remainder
  return (loan.income ? -remaining : remaining) < 0.000001;
}

Future createNewSubscriptionTransaction(
    BuildContext context, Transaction transaction,
    {String? closelyRelatedPairedTransactionFk}) async {
  if (transaction.createdAnotherFutureTransaction == false) {
    if (transaction.type == TransactionSpecialType.subscription ||
        transaction.type == TransactionSpecialType.repetitive) {
      int yearOffset = 0;
      int monthOffset = 0;
      int dayOffset = 0;
      if (transaction.reoccurrence == BudgetReoccurence.yearly) {
        yearOffset = transaction.periodLength ?? 0;
      } else if (transaction.reoccurrence == BudgetReoccurence.monthly) {
        monthOffset = transaction.periodLength ?? 0;
      } else if (transaction.reoccurrence == BudgetReoccurence.weekly) {
        dayOffset = (transaction.periodLength ?? 0) * 7;
      } else if (transaction.reoccurrence == BudgetReoccurence.daily) {
        dayOffset = transaction.periodLength ?? 0;
      }
      DateTime newDate = DateTime(
        transaction.dateCreated.year + yearOffset,
        transaction.dateCreated.month + monthOffset,
        transaction.dateCreated.day + dayOffset,
        transaction.dateCreated.hour,
        transaction.dateCreated.minute,
        transaction.dateCreated.second,
        transaction.dateCreated.millisecond,
      );

      // After end date
      if (transaction.endDate != null &&
          transaction.endDate!.isBefore(newDate)) {
        String transactionName = await getTransactionLabel(transaction);
        openSnackbar(
          SnackbarMessage(
            title: "end-date-reached".tr(),
            description: "for".tr().capitalizeFirst + " " + transactionName,
            icon: appStateSettings["outlinedIcons"]
                ? Icons.event_available_outlined
                : Icons.event_available_rounded,
          ),
        );
        return;
      }

      //Goal reached
      if (transaction.objectiveFk != null && transaction.endDate == null) {
        Objective objective =
            await database.getObjectiveInstance(transaction.objectiveFk!);
        if (await isGoalReached(
            Provider.of<AllWallets>(context, listen: false), objective)) {
          openSnackbar(
            SnackbarMessage(
              title: "goal-reached".tr(),
              description: "for".tr().capitalizeFirst + " " + objective.name,
              icon: appStateSettings["outlinedIcons"]
                  ? Icons.event_available_outlined
                  : Icons.event_available_rounded,
            ),
          );
          return;
        }
      }

      //Loan repaid
      if (transaction.objectiveLoanFk != null && transaction.endDate == null) {
        Objective loan =
            await database.getObjectiveInstance(transaction.objectiveLoanFk!);
        // Only repayments stop, lending or borrowing more can continue
        if (transaction.income == loan.income &&
            await isLoanRepaid(
                Provider.of<AllWallets>(context, listen: false), loan)) {
          openSnackbar(
            SnackbarMessage(
              title: "loan-accomplished".tr(),
              description: "for".tr().capitalizeFirst + " " + loan.name,
              icon: appStateSettings["outlinedIcons"]
                  ? Icons.event_available_outlined
                  : Icons.event_available_rounded,
            ),
          );
          return;
        }
      }

      Transaction newTransaction = transaction.copyWith(
        paid: false,
        transactionPk: updatePredictableKey(transaction.transactionPk),
        dateCreated: newDate,
        createdAnotherFutureTransaction: Value(false),
        pairedTransactionFk: closelyRelatedPairedTransactionFk != null
            ? Value(updatePredictableKey(closelyRelatedPairedTransactionFk))
            : Value(null),
      );
      await database.createOrUpdateTransaction(insert: false, newTransaction);
      String transactionName = await getTransactionLabel(transaction);
      openSnackbar(
        SnackbarMessage(
          title: (transaction.income ? "deposited".tr() : "paid".tr()) +
              ": " +
              transactionName,
          description: "created-new-for".tr() +
              " " +
              getWordedDateShort(newDate, lowerCaseTodayTomorrow: true),
          icon: appStateSettings["outlinedIcons"]
              ? Icons.event_repeat_outlined
              : Icons.event_repeat_rounded,
          onTap: () {
            pushRoute(
              context,
              AddTransactionPage(
                transaction: newTransaction,
                routesToPopAfterDelete: RoutesToPopAfterDelete.One,
              ),
            );
          },
        ),
      );
    }
  }
}

int? countTransactionOccurrences({
  required TransactionSpecialType? type,
  required BudgetReoccurence? reoccurrence,
  required int? periodLength,
  required DateTime dateCreated,
  required DateTime? endDate,
}) {
  if (type != TransactionSpecialType.subscription &&
      type != TransactionSpecialType.repetitive) {
    return null;
  }
  if (endDate == null ||
      reoccurrence == null ||
      reoccurrence == BudgetReoccurence.custom ||
      periodLength == null) return null;

  int yearOffset = 0;
  int monthOffset = 0;
  int dayOffset = 0;

  if (reoccurrence == BudgetReoccurence.yearly) {
    yearOffset = periodLength;
  } else if (reoccurrence == BudgetReoccurence.monthly) {
    monthOffset = periodLength;
  } else if (reoccurrence == BudgetReoccurence.weekly) {
    dayOffset = periodLength * 7;
  } else if (reoccurrence == BudgetReoccurence.daily) {
    dayOffset = periodLength;
  }

  DateTime currentDate = dateCreated;

  int occurrenceCount = 0;

  while (!endDate.isBefore(currentDate)) {
    occurrenceCount++;

    currentDate = DateTime(
      currentDate.year + yearOffset,
      currentDate.month + monthOffset,
      currentDate.day + dayOffset,
      currentDate.hour,
      currentDate.minute,
      currentDate.second,
      currentDate.millisecond,
    );

    if (endDate.isBefore(currentDate)) {
      break;
    } else if (occurrenceCount > 999) {
      return null;
    }
  }

  return occurrenceCount;
}

// We create a predictable key when a new repeat transaction is made
// So that when we sync, if the sync client syncs later but it was already automatically marked as paid
// It won't create a new entry (with a random key), it will just replace the entry that we predictably created
// with this key algorithm
// t.l.d.r: it prevents transactions from being duplicated with syncing and auto payments
String updatePredictableKey(String originalKey) {
  if (originalKey.contains("::predict::")) {
    try {
      List<String> parts = originalKey.split("::predict::");
      int currentNumber = int.parse(parts[1]);
      int newNumber = currentNumber + 1;

      return "${parts[0]}::predict::$newNumber";
    } catch (e) {
      print("Error creating predictable key! " + e.toString());
      return uuid.v4();
    }
  } else {
    return "$originalKey::predict::1";
  }
}

Future openPayPopup(
  BuildContext context,
  Transaction transaction, {
  Function? runBefore,
}) async {
  String transactionName = await getTransactionLabel(transaction);
  int? numberRepeats = transaction.createdAnotherFutureTransaction == true
      ? null
      : countTransactionOccurrences(
          type: transaction.type,
          reoccurrence: transaction.reoccurrence,
          periodLength: transaction.periodLength,
          dateCreated: transaction.dateCreated,
          endDate: transaction.endDate,
        );
  String repeatsLeftLabel = numberRepeats == null
      ? ""
      : "\n× " +
          numberRepeats.toString() +
          " " +
          "remain".tr() +
          " " +
          "until".tr() +
          " " +
          getWordedDateShort(transaction.endDate ?? DateTime.now(),
              includeYear: transaction.endDate?.year != DateTime.now().year);
  return await openPopup(
    context,
    icon: appStateSettings["outlinedIcons"]
        ? Icons.check_circle_outlined
        : Icons.check_circle_rounded,
    title: (transaction.income ? "deposit".tr() : "pay".tr()) + "?",
    subtitle: transactionName,
    description: (transaction.income
            ? "deposit-description".tr()
            : "pay-description".tr()) +
        repeatsLeftLabel,
    onCancelLabel: "cancel".tr().tr(),
    onCancel: () {
      popRoute(context, false);
    },
    onExtraLabel: "skip".tr(),
    onExtra: () async {
      if (runBefore != null) await runBefore();
      popRoute(context);
      await markAsSkipped(
        transaction: transaction,
      );
    },
    onSubmitLabel: transaction.income ? "deposit".tr() : "pay".tr(),
    onSubmit: () async {
      if (runBefore != null) await runBefore();
      //double amount = transaction.amount;
      // if (transaction.amount == 0) {
      //   amount = await openBottomSheet(
      //     context,
      //     fullSnap: true,
      //     PopupFramework(
      //       title: "enter-amount".tr(),
      //       underTitleSpace: false,
      //       child: SelectAmount(
      //         setSelectedAmount: (_, __) {},
      //         nextLabel: "set-amount".tr(),
      //         popWithAmount: true,
      //       ),
      //     ),
      //   );
      //   amount = amount.abs() * (transaction.income ? 1 : -1);
      // }
      popRoute(context);
      await markAsPaid(
        transaction: transaction,
      );
    },
  );
}

Future markAsPaid({
  required Transaction transaction,
  // Avoid infinite recursion
  bool updatingCloselyRelated = false,
}) async {
  String? closelyRelatedPairedTransactionFk;
  if (updatingCloselyRelated == false && transaction.categoryFk == "0") {
    Transaction? closelyRelatedTransferCorrectionTransaction = await database
        .getCloselyRelatedBalanceCorrectionTransaction(transaction);
    if (closelyRelatedTransferCorrectionTransaction != null) {
      await markAsPaid(
        transaction: closelyRelatedTransferCorrectionTransaction,
        updatingCloselyRelated: true,
      );
      closelyRelatedPairedTransactionFk =
          closelyRelatedTransferCorrectionTransaction.transactionPk;
    }
  }
  Transaction transactionNew = transaction.copyWith(
    paid: true,
    dateCreated:
        appStateSettings["markAsPaidOnOriginalDay"] ? null : DateTime.now(),
    createdAnotherFutureTransaction: Value(true),
    originalDateDue: Value(transaction.dateCreated),
  );
  await database.createOrUpdateTransaction(transactionNew);
  await createNewSubscriptionTransaction(
    navigatorKey.currentContext!,
    transaction,
    closelyRelatedPairedTransactionFk: closelyRelatedPairedTransactionFk,
  );
  await setUpcomingNotifications(navigatorKey.currentContext!);
}

Future markAsSkipped({
  required Transaction transaction,
  // Avoid infinite recursion
  bool updatingCloselyRelated = false,
}) async {
  String? closelyRelatedPairedTransactionFk;
  if (updatingCloselyRelated == false && transaction.categoryFk == "0") {
    Transaction? closelyRelatedTransferCorrectionTransaction = await database
        .getCloselyRelatedBalanceCorrectionTransaction(transaction);
    if (closelyRelatedTransferCorrectionTransaction != null) {
      await markAsSkipped(
        transaction: closelyRelatedTransferCorrectionTransaction,
        updatingCloselyRelated: true,
      );
      closelyRelatedPairedTransactionFk =
          closelyRelatedTransferCorrectionTransaction.transactionPk;
    }
  }
  Transaction transactionNew = transaction.copyWith(
    skipPaid: true,
    dateCreated: DateTime.now(),
    createdAnotherFutureTransaction: Value(true),
  );
  await database.createOrUpdateTransaction(transactionNew);
  await createNewSubscriptionTransaction(
    navigatorKey.currentContext!,
    transaction,
    closelyRelatedPairedTransactionFk: closelyRelatedPairedTransactionFk,
  );
  await setUpcomingNotifications(navigatorKey.currentContext!);
}

// Records the repayment of a one-time loan, which becomes a long term loan
Future<LoanRepayment> repayLoan(
  Transaction transaction, {
  required double amount,
  required String walletPk,
  required DateTime date,
  required bool isRepaidInFull,
}) async {
  TransactionCategory category =
      await database.getCategory(transaction.categoryFk).$2;
  int numberOfObjectives = (await database.getTotalCountOfObjectives(
          objectiveType: ObjectiveType.loan))[0] ??
      0;
  return await database.repayOneTimeLoan(
    transaction,
    // Invert the polarity, a loan that was lent is income for the objective
    objective: Objective(
      amount: 0,
      income: !transaction.income,
      objectivePk: "-1",
      name: getTransactionLabelSync(transaction, category),
      order: numberOfObjectives,
      dateCreated: transaction.dateCreated,
      pinned: false,
      walletFk: transaction.walletFk,
      iconName: category.iconName,
      emojiIconName: category.emojiIconName,
      colour: category.colour,
      type: ObjectiveType.loan,
      archived: isRepaidInFull,
    ),
    initialRecordName: "initial-record".tr(),
    amount: amount,
    walletFk: walletPk,
    date: date,
  );
}

void openLoansRepaidSnackbar(List<LoanRepayment> repayments,
    {required String title}) {
  bool undone = false;
  openSnackbar(
    SnackbarMessage(
      icon: appStateSettings["outlinedIcons"]
          ? Icons.check_circle_outlined
          : Icons.check_circle_rounded,
      title: title,
      description: (repayments.length > 1
              ? repayments.length.toString() +
                  " " +
                  "transactions".tr().toLowerCase() +
                  " - "
              : "") +
          "msg-tap-to-undo".tr(),
      timeout: Duration(milliseconds: 5000),
      onTap: () async {
        if (undone) return;
        undone = true;
        for (LoanRepayment repayment in repayments.reversed) {
          await database.undoLoanRepayment(repayment);
        }
      },
    ),
  );
}

// The date and account of a repayment
class LoanRepaymentDetails extends StatefulWidget {
  const LoanRepaymentDetails({
    required this.date,
    required this.walletPk,
    required this.setDate,
    required this.setWalletPk,
    super.key,
  });
  final DateTime date;
  final String walletPk;
  final Function(DateTime) setDate;
  final Function(String) setWalletPk;

  @override
  State<LoanRepaymentDetails> createState() => _LoanRepaymentDetailsState();
}

class _LoanRepaymentDetailsState extends State<LoanRepaymentDetails> {
  late DateTime date = widget.date;
  late String walletPk = widget.walletPk;

  Widget detail({
    required IconData icon,
    required String label,
    required String value,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(top: 8),
      child: Tappable(
        color: Theme.of(context).colorScheme.primary.withOpacity(0.1),
        borderRadius: 12,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 15, vertical: 12),
          child: Row(
            children: [
              Icon(icon, color: Theme.of(context).colorScheme.primary),
              SizedBox(width: 12),
              TextFont(text: label, fontSize: 16),
              SizedBox(width: 12),
              Expanded(
                child: TextFont(
                  text: value,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  textAlign: TextAlign.end,
                  maxLines: 2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    AllWallets allWallets = Provider.of<AllWallets>(context);
    return Column(
      children: [
        detail(
          icon: appStateSettings["outlinedIcons"]
              ? Icons.calendar_month_outlined
              : Icons.calendar_month_rounded,
          label: "date".tr(),
          value: getWordedDateShort(date,
              includeYear: date.year != DateTime.now().year),
          onTap: () async {
            DateTime? picked = await showCustomDatePicker(context, date);
            if (picked == null || mounted == false) return;
            setState(() {
              date = date.copyWith(
                  year: picked.year, month: picked.month, day: picked.day);
            });
            widget.setDate(date);
          },
        ),
        if (allWallets.list.length > 1)
          detail(
            icon: appStateSettings["outlinedIcons"]
                ? Icons.account_balance_wallet_outlined
                : Icons.account_balance_wallet_rounded,
            label: "account".tr(),
            value: allWallets.indexedByPk[walletPk]?.name ?? "",
            onTap: () async {
              TransactionWallet? picked = await selectWalletPopup(
                context,
                selectedWallet: allWallets.indexedByPk[walletPk],
                allowEditWallet: false,
              );
              if (picked == null || mounted == false) return;
              setState(() {
                walletPk = picked.walletPk;
              });
              widget.setWalletPk(walletPk);
            },
          ),
      ],
    );
  }
}

Future openPayDebtCreditPopup(
  BuildContext context,
  Transaction transaction, {
  Function? runBefore,
}) async {
  String transactionName = await getTransactionLabel(transaction);
  AllWallets allWallets = Provider.of<AllWallets>(context, listen: false);
  DateTime repaymentDate = DateTime.now();
  String repaymentWalletPk = transaction.walletFk;
  return await openPopup(
    context,
    icon: appStateSettings["outlinedIcons"]
        ? Icons.check_circle_outlined
        : Icons.check_circle_rounded,
    title: (transaction.type == TransactionSpecialType.credit
            ? "collect".tr()
            : transaction.type == TransactionSpecialType.debt
                ? "settled".tr()
                : "") +
        "?",
    subtitle: transactionName,
    description: transaction.type == TransactionSpecialType.credit
        ? "collect-description".tr()
        : transaction.type == TransactionSpecialType.debt
            ? "settle-description".tr()
            : "",
    onCancelLabel: "cancel".tr(),
    onCancel: () {
      popRoute(context, false);
    },
    onSubmitLabel: transaction.type == TransactionSpecialType.credit
        ? "collect-all".tr()
        : transaction.type == TransactionSpecialType.debt
            ? "settle-all".tr()
            : "",
    descriptionWidget: LoanRepaymentDetails(
      date: repaymentDate,
      walletPk: repaymentWalletPk,
      setDate: (date) => repaymentDate = date,
      setWalletPk: (walletPk) => repaymentWalletPk = walletPk,
    ),
    onSubmit: () async {
      // The repayment can go to an account with another currency
      double amount = transaction.amount.abs() *
          amountRatioToPrimaryCurrencyGivenPk(
              allWallets, transaction.walletFk) /
          amountRatioToPrimaryCurrencyGivenPk(allWallets, repaymentWalletPk);
      if (runBefore != null) await runBefore();
      popRoute(context, true);
      LoanRepayment repayment = await repayLoan(
        transaction,
        amount: amount,
        walletPk: repaymentWalletPk,
        date: repaymentDate,
        isRepaidInFull: true,
      );
      openLoansRepaidSnackbar(
        [repayment],
        title: transaction.type == TransactionSpecialType.credit
            ? "collected".tr()
            : "settled".tr(),
      );
    },
    onExtraLabel2: transaction.type == TransactionSpecialType.credit
        ? "partially-collect".tr()
        : transaction.type == TransactionSpecialType.debt
            ? "partially-settle".tr()
            : "",
    onExtra2: () async {
      double selectedAmount = transaction.amount.abs();
      String selectedWalletFk = transaction.walletFk;

      dynamic result = await openBottomSheet(
        context,
        fullSnap: true,
        PopupFramework(
          title: transaction.type == TransactionSpecialType.credit
              ? "amount-collected".tr()
              : transaction.type == TransactionSpecialType.debt
                  ? "amount-settled".tr()
                  : "",
          hasPadding: false,
          underTitleSpace: false,
          child: SelectAmount(
            amountPassed: selectedAmount.toString(),
            padding: EdgeInsetsDirectional.symmetric(horizontal: 18),
            onlyShowCurrencyIcon: true,
            selectedWalletPk: selectedWalletFk,
            walletPkForCurrency: selectedWalletFk,
            setSelectedWalletPk: (walletFk) {
              selectedWalletFk = walletFk;
            },
            allowZero: true,
            allDecimals: true,
            convertToMoney: true,
            setSelectedAmount: (amount, __) {
              selectedAmount = amount;
            },
            next: () {
              popRoute(context, true);
            },
            nextLabel: "set-amount".tr(),
            currencyKey: null,
            enableWalletPicker: true,
          ),
        ),
      );
      if (selectedAmount == 0 || result != true) return;

      if (runBefore != null) await runBefore();
      popRoute(context, true);
      await repayLoan(
        transaction,
        amount: selectedAmount,
        walletPk: selectedWalletFk,
        date: DateTime.now(),
        isRepaidInFull: false,
      );
    },
  );
}

Future openRemoveSkipPopup(
  BuildContext context,
  Transaction transaction, {
  Function? runBefore,
}) async {
  String transactionName = await getTransactionLabel(transaction);
  return await openPopup(
    context,
    icon: appStateSettings["outlinedIcons"]
        ? Icons.unpublished_outlined
        : Icons.unpublished_rounded,
    title: "remove-skip".tr() + "?",
    subtitle: transactionName,
    description: "remove-skip-description".tr(),
    onCancelLabel: "cancel".tr(),
    onCancel: () {
      popRoute(context, false);
    },
    onSubmitLabel: "remove".tr(),
    onSubmit: () async {
      if (runBefore != null) await runBefore();

      Transaction transactionNew = transaction.copyWith(skipPaid: false);
      popRoute(context, true);
      await database.createOrUpdateTransaction(transactionNew);
      await setUpcomingNotifications(navigatorKey.currentContext!);
    },
  );
}

Future openUnpayPopup(
  BuildContext context,
  Transaction transaction, {
  Function? runBefore,
}) async {
  String transactionName = await getTransactionLabel(transaction);
  return await openPopup(context,
      icon: appStateSettings["outlinedIcons"]
          ? Icons.unpublished_outlined
          : Icons.unpublished_rounded,
      title: "remove-payment".tr() + "?",
      subtitle: transactionName,
      description: "remove-payment-description".tr(),
      onCancelLabel: "cancel".tr(),
      onCancel: () {
        popRoute(context, false);
      },
      onSubmitLabel: "remove".tr(),
      onSubmit: () async {
        if (runBefore != null) await runBefore();
        await database.deleteTransaction(transaction.transactionPk);
        Transaction transactionNew = transaction.copyWith(
          paid: false,
          sharedKey: Value(null),
          transactionOriginalOwnerEmail: Value(null),
          sharedDateUpdated: Value(null),
          sharedStatus: Value(null),
        );
        popRoute(context, true);
        await database.createOrUpdateTransaction(transactionNew);
        await setUpcomingNotifications(navigatorKey.currentContext!);
      });
}

Future openUnpayDebtCreditPopup(
  BuildContext context,
  Transaction transaction, {
  Function? runBefore,
}) async {
  String transactionName = await getTransactionLabel(transaction);
  return await openPopup(
    context,
    icon: appStateSettings["outlinedIcons"]
        ? Icons.unpublished_outlined
        : Icons.unpublished_rounded,
    title: "remove-payment".tr() + "?",
    subtitle: transactionName,
    description: "remove-payment-description".tr(),
    onCancelLabel: "cancel".tr(),
    onCancel: () {
      popRoute(context, false);
    },
    onSubmitLabel: "remove".tr(),
    onSubmit: () async {
      if (runBefore != null) await runBefore();
      Transaction transactionNew = transaction.copyWith(
        //we want it to count towards the total now - net is not zero
        paid: true,
      );
      popRoute(context, true);
      await database.createOrUpdateTransaction(transactionNew,
          updateSharedEntry: false);
    },
  );
}

Future<bool> markSubscriptionsAsPaid(BuildContext context,
    {int? iteration}) async {
  if (appStateSettings["automaticallyPaySubscriptions"] ||
      appStateSettings["automaticallyPayRepetitive"]) {
    // Loop through, because a new one that was created automatically may be past due
    if (iteration != null && iteration > 50) {
      return true;
    }
    List<Transaction> subscriptions = [
      if (appStateSettings["automaticallyPaySubscriptions"])
        ...(await database.getAllSubscriptions().$2),
      if (appStateSettings["automaticallyPayRepetitive"])
        ...(await database.getAllOverdueRepetitiveTransactions().$2)
    ];

    // Handle creation of paired transfer entries
    Map<String, String> relatedMatchingPairs =
        findMatchingPairsPks(subscriptions);

    bool hasUpdatedASubscription = false;
    for (Transaction transaction in subscriptions) {
      // Only mark it as paid if it was not marked as unpaid at any point (createdAnotherFutureTransaction == false)
      // Add one minute so that if a notification is tapped right away, it will automatically be marked as paid since it will be overdue
      if (transaction.createdAnotherFutureTransaction != true &&
          transaction.dateCreated
              .isBefore(DateTime.now().add(Duration(minutes: 1)))) {
        hasUpdatedASubscription = true;
        Transaction transactionNew = transaction.copyWith(
          paid: true,
          dateCreated: transaction.dateCreated,
          createdAnotherFutureTransaction: Value(true),
        );
        await database.createOrUpdateTransaction(transactionNew);
        if (transaction.categoryFk == "0" &&
            transaction.pairedTransactionFk != null &&
            relatedMatchingPairs[transaction.pairedTransactionFk] != null) {
          // print("PAIR:" +
          //     relatedMatchingPairs[transaction.transactionPk].toString());
          await createNewSubscriptionTransaction(context, transaction,
              closelyRelatedPairedTransactionFk:
                  relatedMatchingPairs[transaction.transactionPk]);
        } else {
          await createNewSubscriptionTransaction(context, transaction);
        }
      }
    }
    if (hasUpdatedASubscription) {
      await markSubscriptionsAsPaid(context, iteration: (iteration ?? 0) + 1);
    }
    print("Automatically paid subscriptions with iteration: " +
        iteration.toString());
  }
  return true;
}

Future<bool> markUpcomingAsPaid() async {
  if (appStateSettings["automaticallyPayUpcoming"]) {
    List<Transaction> upcoming =
        await database.getAllOverdueUpcomingTransactions().$2;
    for (Transaction transaction in upcoming) {
      // Only mark it as paid if it was not marked as unpaid at any point (createdAnotherFutureTransaction == false)
      // Add one minute so that if a notification is tapped right away, it will automatically be marked as paid since it will be overdue
      if (transaction.createdAnotherFutureTransaction != true &&
          transaction.dateCreated
              .isBefore(DateTime.now().add(Duration(minutes: 1)))) {
        Transaction transactionNew = transaction.copyWith(
          paid: true,
          dateCreated: transaction.dateCreated,
        );
        await database.createOrUpdateTransaction(transactionNew);
      }
    }
    print("Automatically paid upcoming transactions");
  }
  return true;
}

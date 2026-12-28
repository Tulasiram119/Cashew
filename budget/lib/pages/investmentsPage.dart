import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/pages/editWalletsPage.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/fundPrices.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/fab.dart';
import 'package:budget/widgets/fadeIn.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/noResults.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/selectAmount.dart';
import 'package:budget/widgets/selectedTransactionsAppBar.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/textInput.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:budget/widgets/transactionEntry/transactionEntry.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

String investmentTypeName(InvestmentType type) {
  switch (type) {
    case InvestmentType.mutualFund:
      return "mutual-fund".tr();
    case InvestmentType.fixedDeposit:
      return "fixed-deposit".tr();
    case InvestmentType.other:
      return "other-investment".tr();
  }
}

// Amounts of an investment are in the currency of its funding account
String investmentMoney(BuildContext context, double amount, String walletFk) {
  final AllWallets allWallets = Provider.of<AllWallets>(context);
  return convertToMoney(
    allWallets,
    amount,
    currencyKey: allWallets.indexedByPk[walletFk]?.currency,
    addCurrencyName: allWallets.allContainSameCurrency() == false,
  );
}

Future<void> selectInvestmentAmount(
  BuildContext context, {
  required String title,
  required String walletFk,
  required double initialAmount,
  required Function(double amount) onSelected,
  bool allowZero = true,
}) async {
  double amount = initialAmount;
  await openBottomSheet(
    context,
    fullSnap: true,
    PopupFramework(
      title: title,
      hasPadding: false,
      underTitleSpace: false,
      child: SelectAmount(
        padding: EdgeInsetsDirectional.symmetric(horizontal: 18),
        walletPkForCurrency: walletFk,
        onlyShowCurrencyIcon: true,
        allowZero: allowZero,
        amountPassed: initialAmount == 0 ? "" : initialAmount.toString(),
        setSelectedAmount: (value, _) {
          amount = value.abs();
        },
        next: () async {
          popRoute(context);
          onSelected(amount);
        },
        nextLabel: "set-amount".tr(),
      ),
    ),
  );
}

class InvestmentFigure extends StatelessWidget {
  const InvestmentFigure({
    required this.label,
    required this.value,
    this.color,
    super.key,
  });
  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(child: TextFont(text: label, fontSize: 16, maxLines: 2)),
          SizedBox(width: 10),
          TextFont(
            text: value,
            fontSize: 17,
            fontWeight: FontWeight.bold,
            textColor: color,
          ),
        ],
      ),
    );
  }
}

class InvestmentCard extends StatelessWidget {
  const InvestmentCard({required this.child, this.onTap, super.key});
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsetsDirectional.symmetric(
          horizontal: getHorizontalPaddingConstrained(context) + 13,
          vertical: 5),
      child: Tappable(
        color: getColor(context, "lightDarkAccentHeavyLight"),
        borderRadius: 15,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 18, vertical: 12),
          child: child,
        ),
      ),
    );
  }
}

Color? gainColor(BuildContext context, double gain) {
  if (gain.abs() < 0.005) return null;
  return getColor(context, gain > 0 ? "incomeAmount" : "expenseAmount");
}

String gainText(BuildContext context, InvestmentWithInvested item) {
  String text = investmentMoney(context, item.gain, item.investment.walletFk);
  if (item.gain > 0) text = "+" + text;
  if (item.invested > 0)
    text += " (" + (item.gain / item.invested * 100).toStringAsFixed(1) + "%)";
  return text;
}

String unitsText(double units) =>
    units.toStringAsFixed(4).replaceFirst(RegExp(r"\.?0+$"), "");

// Price of one unit in the currency of the funding account, prices are in rupees
double unitPrice(BuildContext context, SecurityPrice price, String walletFk) {
  final String? currency = Provider.of<AllWallets>(context, listen: false)
      .indexedByPk[walletFk]
      ?.currency;
  if (currency == null) return price.price;
  return price.price * (amountRatioFromToCurrency("inr", currency) ?? 1);
}

String navText(SecurityPrice price) {
  String text = "\u20b9" +
      unitsText(price.price) +
      " \u00b7 " +
      getWordedDateShortMore(price.priceDate, includeYear: true);
  if (DateTime.now().difference(price.priceDate).inDays > 7)
    text += " \u00b7 " + "price-outdated".tr();
  return text;
}

// Units need more decimals than money, so not the amount keypad
Future<void> enterUnits(
  BuildContext context, {
  required double initialUnits,
  required Function(double units) onSelected,
}) async {
  String text = initialUnits == 0 ? "" : unitsText(initialUnits);
  void submit() {
    final double? units = double.tryParse(text.trim().replaceAll(",", ""));
    if (units == null || units < 0 || !units.isFinite) {
      openSnackbar(SnackbarMessage(title: "enter-valid-units".tr()));
      return;
    }
    popRoute(context);
    onSelected(units);
  }

  await openBottomSheet(
    context,
    popupWithKeyboard: true,
    PopupFramework(
      title: "units".tr(),
      child: Column(
        children: [
          TextInput(
            labelText: "units".tr(),
            initialValue: text,
            autoFocus: true,
            keyboardType: TextInputType.numberWithOptions(decimal: true),
            padding: EdgeInsetsDirectional.zero,
            onChanged: (value) => text = value,
            onSubmitted: (_) => submit(),
          ),
          SizedBox(height: 12),
          Button(label: "set-amount".tr(), onTap: submit),
        ],
      ),
    ),
  );
}

class FundSearchPage extends StatefulWidget {
  const FundSearchPage({required this.onSelected, super.key});
  final Function(FundPrice fund) onSelected;

  @override
  State<FundSearchPage> createState() => _FundSearchPageState();
}

class _FundSearchPageState extends State<FundSearchPage> {
  late Future<List<FundPrice>> funds = downloadFundPrices();
  String search = "";

  // Every word has to appear, in any order
  List<FundPrice> matches(List<FundPrice> all) {
    final List<String> words =
        search.toLowerCase().split(" ").where((w) => w != "").toList();
    if (words.isEmpty) return [];
    return all
        .where((fund) {
          final String name = fund.name.toLowerCase();
          return words.every((word) => name.contains(word));
        })
        .take(50)
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    return PageFramework(
      title: "find-fund".tr(),
      dragDownToDismiss: true,
      listWidgets: [
        TextInput(
          labelText: "search-fund".tr(),
          autoFocus: true,
          onChanged: (value) => setState(() => search = value),
        ),
        SizedBox(height: 5),
        FutureBuilder<List<FundPrice>>(
          future: funds,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return InvestmentCard(
                onTap: () => setState(() {
                  funds = downloadFundPrices(force: true);
                }),
                child: TextFont(
                    text: "fund-prices-failed".tr(), fontSize: 16, maxLines: 5),
              );
            }
            if (snapshot.data == null) {
              return Padding(
                padding: const EdgeInsetsDirectional.all(30),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            return Column(
              children: [
                for (FundPrice fund in matches(snapshot.data!))
                  InvestmentCard(
                    onTap: () {
                      popRoute(context);
                      widget.onSelected(fund);
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextFont(text: fund.name, fontSize: 15, maxLines: 4),
                        TextFont(
                          text: "\u20b9" + unitsText(fund.price),
                          fontSize: 13,
                          textColor: getColor(context, "textLight"),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
        SizedBox(height: 30),
      ],
    );
  }
}

class InvestmentsPage extends StatefulWidget {
  const InvestmentsPage({super.key});

  @override
  State<InvestmentsPage> createState() => _InvestmentsPageState();
}

class _InvestmentsPageState extends State<InvestmentsPage> {
  @override
  void initState() {
    super.initState();
    refreshFundPrices();
  }

  Widget investmentEntry(BuildContext context, InvestmentWithInvested item) {
    return InvestmentCard(
      onTap: () => pushRoute(
          context, InvestmentPage(investmentPk: item.investment.investmentPk)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InvestmentFigure(
            label: item.investment.name,
            value:
                investmentMoney(context, item.value, item.investment.walletFk),
          ),
          Row(
            children: [
              Expanded(
                child: TextFont(
                  text: investmentTypeName(item.investment.type),
                  fontSize: 14,
                  textColor: getColor(context, "textLight"),
                ),
              ),
              TextFont(
                text: gainText(context, item),
                fontSize: 14,
                textColor: gainColor(context, item.gain),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PageFramework(
      title: "investments".tr(),
      dragDownToDismiss: true,
      floatingActionButton: AnimateFABDelayed(
        fab: AddFAB(
          tooltip: "add-investment".tr(),
          openPage: AddInvestmentPage(),
        ),
      ),
      slivers: [
        StreamBuilder<List<InvestmentWithInvested>>(
          stream: database.watchInvestmentsWithInvested(),
          builder: (context, snapshot) {
            if (snapshot.data == null) return SliverToBoxAdapter();
            final List<InvestmentWithInvested> all = snapshot.data!;
            if (all.isEmpty)
              return SliverToBoxAdapter(
                  child: NoResults(message: "no-investments".tr()));

            final AllWallets allWallets = Provider.of<AllWallets>(context);
            final active =
                all.where((item) => !item.investment.archived).toList();
            final archived =
                all.where((item) => item.investment.archived).toList();
            double totalValue = 0;
            double totalGain = 0;
            for (InvestmentWithInvested item in active) {
              final double ratio = amountRatioToPrimaryCurrency(allWallets,
                  allWallets.indexedByPk[item.investment.walletFk]?.currency);
              totalValue += item.value * ratio;
              totalGain += item.gain * ratio;
            }

            return SliverList(
              delegate: SliverChildListDelegate([
                InvestmentCard(
                  child: Column(
                    children: [
                      InvestmentFigure(
                        label: "total-value".tr(),
                        value: convertToMoney(allWallets, totalValue),
                      ),
                      InvestmentFigure(
                        label: "gain".tr(),
                        value: convertToMoney(allWallets, totalGain),
                        color: gainColor(context, totalGain),
                      ),
                    ],
                  ),
                ),
                for (InvestmentWithInvested item in active)
                  investmentEntry(context, item),
                if (archived.isNotEmpty)
                  ExpansionTile(
                    title: TextFont(
                        text: "archived-investments".tr(), fontSize: 17),
                    children: [
                      for (InvestmentWithInvested item in archived)
                        investmentEntry(context, item),
                    ],
                  ),
                SizedBox(height: 75),
              ]),
            );
          },
        ),
      ],
    );
  }
}

class AddInvestmentPage extends StatefulWidget {
  const AddInvestmentPage({this.investment, super.key});
  final Investment? investment;

  @override
  State<AddInvestmentPage> createState() => _AddInvestmentPageState();
}

class _AddInvestmentPageState extends State<AddInvestmentPage> {
  late String name = widget.investment?.name ?? "";
  late String note = widget.investment?.note ?? "";
  late InvestmentType type =
      widget.investment?.type ?? InvestmentType.mutualFund;
  late String walletFk =
      widget.investment?.walletFk ?? appStateSettings["selectedWalletPk"];
  late double openingAmount = widget.investment?.openingAmount ?? 0;
  late double currentValue = widget.investment?.currentValue ?? 0;
  late bool archived = widget.investment?.archived ?? false;
  late String? priceCode = widget.investment?.priceCode;
  // All units held, including those from linked transactions
  late double units = widget.investment?.openingUnits ?? 0;
  double trackedUnits = 0;
  SecurityPrice? price;
  FundPrice? pickedFund;
  bool hasTransactions = false;
  bool saving = false;

  bool get isPriced => type == InvestmentType.mutualFund && priceCode != null;

  @override
  void initState() {
    super.initState();
    if (widget.investment != null) {
      database
          .watchTransactionsOfInvestment(widget.investment!.investmentPk)
          .first
          .then((linked) {
        if (mounted) setState(() => hasTransactions = linked.isNotEmpty);
      });
      database
          .getInvestmentWithInvested(widget.investment!.investmentPk)
          .then((item) {
        if (!mounted) return;
        setState(() {
          trackedUnits = item.units - item.investment.openingUnits;
          units = item.units;
          price = item.price;
          currentValue = item.value;
        });
      });
    }
  }

  Future<void> save() async {
    if (name.trim() == "") {
      openSnackbar(SnackbarMessage(title: "investment-name-required".tr()));
      return;
    }
    if (saving) return;
    saving = true;
    if (isPriced && pickedFund != null) await saveFundPrice(pickedFund!);
    final Investment? existing = widget.investment;
    final DateTime now = DateTime.now();
    final int order = existing?.order ??
        (await database.watchAllInvestments(includeArchived: true).first)
            .length;
    await database.createOrUpdateInvestment(
      insert: existing == null,
      Investment(
        investmentPk: existing?.investmentPk ?? "-1",
        name: name,
        type: type,
        walletFk: walletFk,
        openingAmount: openingAmount,
        currentValue: currentValue,
        priceCode: isPriced ? priceCode : null,
        openingUnits: isPriced ? units - trackedUnits : 0,
        valueDate: existing != null && existing.currentValue == currentValue
            ? existing.valueDate
            : now,
        note: note,
        archived: archived,
        order: order,
        dateCreated: existing?.dateCreated ?? now,
      ),
    );
    if (mounted) popRoute(context);
  }

  Widget option(String label, String value, VoidCallback onTap) {
    return InvestmentCard(
      onTap: onTap,
      // A fund name is too long to sit beside its label
      child: value.length > 24
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFont(text: label, fontSize: 14),
                TextFont(
                    text: value,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    maxLines: 4),
              ],
            )
          : InvestmentFigure(label: label, value: value),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AllWallets allWallets = Provider.of<AllWallets>(context);
    return PageFramework(
      title: widget.investment == null
          ? "add-investment".tr()
          : "edit-investment".tr(),
      dragDownToDismiss: true,
      listWidgets: [
        TextInput(
          key: ValueKey(priceCode),
          labelText: "investment-name".tr(),
          initialValue: name,
          onChanged: (value) => name = value,
        ),
        SizedBox(height: 10),
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 18),
          child: Wrap(
            spacing: 8,
            children: [
              for (InvestmentType value in InvestmentType.values)
                ChoiceChip(
                  label: Text(investmentTypeName(value)),
                  selected: type == value,
                  onSelected: (_) => setState(() => type = value),
                ),
            ],
          ),
        ),
        SizedBox(height: 5),
        option("funding-account".tr(),
            allWallets.indexedByPk[walletFk]?.name ?? "", () async {
          // The linked transactions are on this account
          if (hasTransactions) {
            openSnackbar(
                SnackbarMessage(title: "investment-transaction-locked".tr()));
            return;
          }
          final result = await selectWalletPopup(context,
              selectedWallet: allWallets.indexedByPk[walletFk],
              allowEditWallet: false);
          if (result is TransactionWallet)
            setState(() => walletFk = result.walletPk);
        }),
        option("opening-amount".tr(),
            investmentMoney(context, openingAmount, walletFk), () {
          selectInvestmentAmount(
            context,
            title: "opening-amount".tr(),
            walletFk: walletFk,
            initialAmount: openingAmount,
            onSelected: (amount) => setState(() {
              // A new holding is usually worth what was put in
              if (widget.investment == null && currentValue == openingAmount)
                currentValue = amount;
              openingAmount = amount;
            }),
          );
        }),
        if (type == InvestmentType.mutualFund)
          option(
              "fund".tr(),
              priceCode == null
                  ? "find-fund".tr()
                  : (price?.name ?? priceCode!), () {
            pushRoute(
              context,
              FundSearchPage(
                onSelected: (fund) => setState(() {
                  priceCode = fund.code;
                  pickedFund = fund;
                  price = SecurityPrice(
                    priceCode: fund.code,
                    name: fund.name,
                    price: fund.price,
                    priceDate: fund.date,
                  );
                  if (name.trim() == "") name = fund.name;
                }),
              ),
            );
          }),
        if (isPriced) ...[
          option("units-held".tr(), unitsText(units), () {
            enterUnits(context,
                initialUnits: units,
                onSelected: (value) => setState(() => units = value));
          }),
          option("value-by-hand".tr(), "", () {
            setState(() {
              // Keep what it was last worth
              if (price != null)
                currentValue = units * unitPrice(context, price!, walletFk);
              priceCode = null;
              pickedFund = null;
              price = null;
            });
          }),
        ] else
          option("current-value".tr(),
              investmentMoney(context, currentValue, walletFk), () {
            selectInvestmentAmount(
              context,
              title: "current-value".tr(),
              walletFk: walletFk,
              initialAmount: currentValue,
              onSelected: (amount) => setState(() => currentValue = amount),
            );
          }),
        TextInput(
          labelText: "note".tr(),
          initialValue: note,
          onChanged: (value) => note = value,
        ),
        if (widget.investment != null)
          SwitchListTile(
            title: TextFont(text: "archive-investment".tr(), fontSize: 16),
            value: archived,
            onChanged: (value) => setState(() => archived = value),
          ),
        SizedBox(height: 15),
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 18),
          child: Button(label: "save-changes".tr(), onTap: save),
        ),
        SizedBox(height: 30),
      ],
    );
  }
}

class InvestmentPage extends StatelessWidget {
  const InvestmentPage({required this.investmentPk, super.key});
  final String investmentPk;

  Future<void> changeAmount(BuildContext context, InvestmentWithInvested item,
      {required bool withdraw}) async {
    final Investment investment = item.investment;
    await selectInvestmentAmount(
      context,
      title: withdraw ? "withdraw-investment".tr() : "invest".tr(),
      walletFk: investment.walletFk,
      initialAmount: 0,
      allowZero: false,
      onSelected: (amount) async {
        if (amount == 0) return;
        if (investment.priceCode != null) {
          // An estimate, the fund statement has the exact number
          final double perUnit = item.price == null
              ? 0
              : unitPrice(context, item.price!, investment.walletFk);
          await enterUnits(
            context,
            initialUnits: perUnit > 0 ? amount / perUnit : 0,
            onSelected: (units) async {
              if (units == 0 || (withdraw && units > item.units + 0.00005)) {
                openSnackbar(SnackbarMessage(title: "enter-valid-units".tr()));
                return;
              }
              await database.changeInvestmentAmount(
                  investmentPk, withdraw ? -amount : amount,
                  units: units);
            },
          );
          return;
        }
        if (withdraw && amount > investment.currentValue) {
          final result = await openPopup(
            context,
            title: "withdraw-investment".tr(),
            description: "withdraw-more-than-value".tr(),
            onSubmitLabel: "ok".tr(),
            onSubmit: () => popRoute(context, true),
            onCancelLabel: "cancel".tr(),
            onCancel: () => popRoute(context, false),
          );
          if (result != true) return;
        }
        await database.changeInvestmentAmount(
            investmentPk, withdraw ? -amount : amount);
      },
    );
  }

  Future<void> delete(BuildContext context, Investment investment) async {
    bool? deleteLinked;
    await openPopup(
      context,
      title: "delete-investment-question".tr(),
      subtitle: investment.name,
      description: "delete-investment-description".tr(),
      onSubmitLabel: "keep-transactions".tr(),
      onSubmit: () {
        deleteLinked = false;
        popRoute(context);
      },
      onExtraLabel: "delete-with-transactions".tr(),
      onExtra: () {
        deleteLinked = true;
        popRoute(context);
      },
      onCancelLabel: "cancel".tr(),
      onCancel: () => popRoute(context),
    );
    if (deleteLinked == null) return;
    popRoute(context);
    await database.deleteInvestment(investmentPk,
        deleteLinkedTransactions: deleteLinked!);
  }

  @override
  Widget build(BuildContext context) {
    final String pageId = "Investment" + investmentPk;
    return StreamBuilder<List<InvestmentWithInvested>>(
      stream: database.watchInvestmentsWithInvested(),
      builder: (context, snapshot) {
        final InvestmentWithInvested? item = snapshot.data
            ?.where((item) => item.investment.investmentPk == investmentPk)
            .firstOrNull;
        final Investment? investment = item?.investment;
        return PageFramework(
          title: investment?.name ?? "investment".tr(),
          listID: pageId,
          dragDownToDismiss: true,
          selectedTransactionsAppBar:
              SelectedTransactionsAppBar(pageID: pageId),
          slivers: [
            if (item != null)
              SliverToBoxAdapter(
                child: Column(
                  children: [
                    InvestmentCard(
                      child: Column(
                        children: [
                          InvestmentFigure(
                            label: "current-value".tr(),
                            value: investmentMoney(
                                context, item.value, investment!.walletFk),
                          ),
                          InvestmentFigure(
                            label: "net-invested".tr(),
                            value: investmentMoney(
                                context, item.invested, investment.walletFk),
                          ),
                          InvestmentFigure(
                            label: "gain".tr(),
                            value: gainText(context, item),
                            color: gainColor(context, item.gain),
                          ),
                          if (investment.priceCode != null) ...[
                            InvestmentFigure(
                                label: "units-held".tr(),
                                value: unitsText(item.units)),
                            InvestmentFigure(
                                label: "nav".tr(),
                                value: item.price == null
                                    ? "no-price-yet".tr()
                                    : navText(item.price!)),
                            if (item.price != null)
                              InvestmentFigure(
                                  label: item.price!.name, value: ""),
                          ] else
                            InvestmentFigure(
                              label: "value-as-of".tr(),
                              value: getWordedDateShortMore(
                                  investment.valueDate,
                                  includeYear: true),
                            ),
                          if (investment.note != "")
                            InvestmentFigure(label: investment.note, value: ""),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsetsDirectional.symmetric(
                          horizontal: 13, vertical: 8),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          Button(
                            label: "invest".tr(),
                            onTap: () =>
                                changeAmount(context, item, withdraw: false),
                          ),
                          Button(
                            label: "withdraw-investment".tr(),
                            onTap: () =>
                                changeAmount(context, item, withdraw: true),
                          ),
                          if (investment.priceCode != null)
                            Button(
                              label: "refresh-price".tr(),
                              onTap: () async {
                                if (!await refreshFundPrices(force: true))
                                  openSnackbar(SnackbarMessage(
                                      title: "fund-prices-failed".tr()));
                              },
                            )
                          else
                            Button(
                              label: "update-value".tr(),
                              onTap: () => selectInvestmentAmount(
                                context,
                                title: "update-value".tr(),
                                walletFk: investment.walletFk,
                                initialAmount: investment.currentValue,
                                onSelected: (amount) =>
                                    database.createOrUpdateInvestment(
                                  investment.copyWith(
                                    currentValue: amount,
                                    valueDate: DateTime.now(),
                                  ),
                                ),
                              ),
                            ),
                          Button(
                            label: "edit-investment".tr(),
                            onTap: () => pushRoute(context,
                                AddInvestmentPage(investment: investment)),
                          ),
                          Button(
                            label: "delete-investment".tr(),
                            onTap: () => delete(context, investment),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            StreamBuilder<List<Transaction>>(
              stream: database.watchTransactionsOfInvestment(investmentPk),
              builder: (context, snapshot) {
                final List<Transaction> linked = snapshot.data ?? [];
                return SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) => TransactionEntry(
                      openPage: AddTransactionPage(
                        transaction: linked[index],
                        routesToPopAfterDelete: RoutesToPopAfterDelete.One,
                      ),
                      transaction: linked[index],
                      listID: pageId,
                    ),
                    childCount: linked.length,
                  ),
                );
              },
            ),
            SliverToBoxAdapter(child: SizedBox(height: 55)),
          ],
        );
      },
    );
  }
}

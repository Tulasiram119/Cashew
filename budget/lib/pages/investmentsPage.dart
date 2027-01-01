import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart' hide DateUtils;
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/pages/editWalletsPage.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/fundPrices.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/countNumber.dart';
import 'package:budget/widgets/dateDivider.dart';
import 'package:budget/widgets/dropdownSelect.dart';
import 'package:budget/widgets/saveBottomButton.dart';
import 'package:budget/widgets/selectChips.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/fab.dart';
import 'package:budget/widgets/fadeIn.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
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
import 'package:budget/widgets/navigationSidebar.dart';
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
String investmentMoney(BuildContext context, double amount, String walletFk,
    {bool listen = true}) {
  final AllWallets allWallets =
      Provider.of<AllWallets>(context, listen: listen);
  return convertToMoney(
    allWallets,
    amount,
    currencyKey: allWallets.indexedByPk[walletFk]?.currency,
    addCurrencyName: allWallets.allContainSameCurrency() == false,
  );
}

// Price of one unit in the currency of the funding account, prices are in rupees
double unitPrice(BuildContext context, SecurityPrice price, String walletFk) {
  final String? currency = Provider.of<AllWallets>(context, listen: false)
      .indexedByPk[walletFk]
      ?.currency;
  if (currency == null) return price.price;
  return price.price * (amountRatioFromToCurrency("inr", currency) ?? 1);
}

// Cashew's textLight is too faint for details that have to be read, such as
// which plan of a fund this is
Color mutedColor(BuildContext context) =>
    getColor(context, "black").withOpacity(0.65);

IconData investmentTypeIcon(InvestmentType type) {
  final bool outlined = appStateSettings["outlinedIcons"];
  switch (type) {
    case InvestmentType.mutualFund:
      return outlined ? Icons.show_chart_outlined : Icons.show_chart_rounded;
    case InvestmentType.fixedDeposit:
      return outlined ? Icons.lock_clock_outlined : Icons.lock_clock_rounded;
    case InvestmentType.other:
      return outlined ? Icons.savings_outlined : Icons.savings_rounded;
  }
}

Color investmentTypeColor(BuildContext context, InvestmentType type) {
  final ColorScheme colors = Theme.of(context).colorScheme;
  switch (type) {
    case InvestmentType.mutualFund:
      return colors.primary;
    case InvestmentType.fixedDeposit:
      return colors.tertiary;
    case InvestmentType.other:
      return colors.outline;
  }
}

String unitsText(double units) =>
    units.toStringAsFixed(4).replaceFirst(RegExp(r"\.?0+$"), "");

String navText(double price) => "\u20b9" + unitsText(price);

bool isPriceOutdated(SecurityPrice price) =>
    DateTime.now().difference(price.priceDate).inDays > 7;

String gainPercentText(double gain, double invested) {
  if (invested <= 0) return "";
  final double percent = gain / invested * 100;
  return (percent >= 0 ? "+" : "") + percent.toStringAsFixed(1) + "%";
}

Color? gainColor(BuildContext context, double gain) {
  if (gain.abs() < 0.005) return null;
  return getColor(context, gain > 0 ? "incomeAmount" : "expenseAmount");
}

Future<void> refreshPricesWithMessage() async {
  final bool success = await refreshFundPrices(force: true);
  openSnackbar(
    success
        ? SnackbarMessage(
            title: "prices-updated".tr(), icon: Icons.check_rounded)
        : SnackbarMessage(
            title: "fund-prices-failed".tr(), icon: Icons.wifi_off_rounded),
  );
}

Future<void> selectInvestmentAmount(
  BuildContext context, {
  required String title,
  required String walletFk,
  required double initialAmount,
  required Function(double amount) onSelected,
  bool allowZero = true,
  // Shown with a button that fills it in
  double? available,
}) async {
  double amount = initialAmount;
  double filledIn = initialAmount;
  final String? availableText = available == null
      ? null
      : investmentMoney(context, available, walletFk, listen: false);
  await openBottomSheet(
    context,
    fullSnap: true,
    PopupFramework(
      title: title,
      subtitle: availableText == null
          ? null
          : "available-value".tr(namedArgs: {"amount": availableText}),
      hasPadding: false,
      underTitleSpace: false,
      child: StatefulBuilder(
        builder: (context, setState) => SelectAmount(
          key: ValueKey(filledIn),
          padding: EdgeInsetsDirectional.symmetric(horizontal: 18),
          walletPkForCurrency: walletFk,
          onlyShowCurrencyIcon: true,
          allowZero: allowZero,
          amountPassed: filledIn == 0 ? "" : filledIn.toString(),
          extraWidgetAboveNumbers: available == null || available <= 0
              ? null
              : Padding(
                  padding: const EdgeInsetsDirectional.only(bottom: 10),
                  child: Center(
                    child: ActionChip(
                      label: Text("withdraw-all".tr()),
                      onPressed: () => setState(() {
                        // To the cent, the keypad shows what is typed
                        filledIn = double.parse(available.toStringAsFixed(2));
                        amount = filledIn;
                      }),
                    ),
                  ),
                ),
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
    ),
  );
}

// Units need more decimals than money, so not the amount keypad
Future<void> enterUnits(
  BuildContext context, {
  required double initialUnits,
  required Function(double units) onSelected,
  String? subtitle,
  bool allowZero = true,
  double? maxUnits,
}) async {
  await openBottomSheet(
    context,
    popupWithKeyboard: true,
    PopupFramework(
      title: "units".tr(),
      subtitle: subtitle,
      child: _UnitsInput(
        initialUnits: initialUnits,
        onSelected: onSelected,
        allowZero: allowZero,
        maxUnits: maxUnits,
      ),
    ),
  );
}

class _UnitsInput extends StatefulWidget {
  const _UnitsInput({
    required this.initialUnits,
    required this.onSelected,
    required this.allowZero,
    required this.maxUnits,
  });
  final double initialUnits;
  final Function(double units) onSelected;
  final bool allowZero;
  final double? maxUnits;

  @override
  State<_UnitsInput> createState() => _UnitsInputState();
}

class _UnitsInputState extends State<_UnitsInput> {
  late String text =
      widget.initialUnits == 0 ? "" : unitsText(widget.initialUnits);
  final FocusNode focusNode = FocusNode();
  String? error;

  @override
  void initState() {
    super.initState();
    // Autofocus does not open the keyboard while the sheet slides in
    Future.delayed(Duration(milliseconds: 250), () {
      if (mounted) focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    focusNode.dispose();
    super.dispose();
  }

  void submit() {
    final double? units = double.tryParse(text.trim().replaceAll(",", ""));
    if (units == null ||
        units < 0 ||
        !units.isFinite ||
        (units == 0 && !widget.allowZero)) {
      setState(() => error = "enter-valid-units".tr());
      return;
    }
    // Units are shown to 4 decimals, so allow for the rounding
    if (widget.maxUnits != null && units > widget.maxUnits! + 0.00005) {
      setState(() => error = "units-more-than-held"
          .tr(namedArgs: {"units": unitsText(widget.maxUnits!)}));
      return;
    }
    popRoute(context);
    widget.onSelected(units);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextInput(
          labelText: "units".tr(),
          initialValue: text,
          focusNode: focusNode,
          keyboardType: TextInputType.numberWithOptions(decimal: true),
          padding: EdgeInsetsDirectional.zero,
          onChanged: (value) {
            text = value;
            if (error != null) setState(() => error = null);
          },
          onSubmitted: (_) => submit(),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(top: 8, start: 4),
            child: TextFont(
              text: error!,
              fontSize: 14,
              maxLines: 3,
              textColor: getColor(context, "expenseAmount"),
            ),
          ),
        SizedBox(height: 12),
        Button(label: "done".tr(), onTap: submit),
      ],
    );
  }
}

class InvestmentCard extends StatelessWidget {
  const InvestmentCard({
    required this.child,
    this.onTap,
    this.color,
    this.padding =
        const EdgeInsetsDirectional.symmetric(horizontal: 16, vertical: 14),
    super.key,
  });
  final Widget child;
  final VoidCallback? onTap;
  final Color? color;
  final EdgeInsetsDirectional padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsetsDirectional.symmetric(
          horizontal: getHorizontalPaddingConstrained(context) + 13,
          vertical: 5),
      child: Tappable(
        color: color ?? getColor(context, "lightDarkAccentHeavyLight"),
        borderRadius: 18,
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

class InvestmentTypeIcon extends StatelessWidget {
  const InvestmentTypeIcon({required this.type, super.key});
  final InvestmentType type;

  @override
  Widget build(BuildContext context) {
    final Color color = investmentTypeColor(context, type);
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: color.withOpacity(0.15),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Icon(investmentTypeIcon(type), size: 23, color: color),
    );
  }
}

// The value, with how much it has gained below it
class InvestmentHeadline extends StatelessWidget {
  const InvestmentHeadline({
    required this.label,
    required this.value,
    required this.gain,
    required this.invested,
    required this.format,
    this.name,
    super.key,
  });
  // A fund name is too long for the title of the page
  final String? name;
  final String label;
  final double value;
  final double gain;
  final double invested;
  final String Function(double amount) format;

  @override
  Widget build(BuildContext context) {
    final Color color = gainColor(context, gain) ?? mutedColor(context);
    final String percent = gainPercentText(gain, invested);
    return Padding(
      padding: const EdgeInsetsDirectional.only(
          start: 20, end: 20, top: 10, bottom: 14),
      child: Column(
        children: [
          if (name != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(bottom: 10),
              child: TextFont(
                text: name!,
                fontSize: 20,
                fontWeight: FontWeight.bold,
                maxLines: 4,
                textAlign: TextAlign.center,
              ),
            ),
          TextFont(
            text: label,
            fontSize: 15,
            textColor: mutedColor(context),
          ),
          SizedBox(height: 2),
          CountNumber(
            count: value,
            initialCount: value,
            duration: Duration(milliseconds: 700),
            textBuilder: (amount) => TextFont(
              text: format(amount),
              fontSize: 36,
              fontWeight: FontWeight.bold,
              textAlign: TextAlign.center,
              autoSizeText: true,
              maxLines: 1,
              minFontSize: 18,
            ),
          ),
          SizedBox(height: 8),
          Container(
            padding: const EdgeInsetsDirectional.symmetric(
                horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: color.withOpacity(0.13),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (gain.abs() >= 0.005) ...[
                  Icon(
                    gain > 0
                        ? Icons.arrow_upward_rounded
                        : Icons.arrow_downward_rounded,
                    size: 16,
                    color: color,
                  ),
                  SizedBox(width: 4),
                ],
                Flexible(
                  child: TextFont(
                    text: format(gain.abs()) +
                        (percent == "" ? "" : "  \u00b7  " + percent),
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    textColor: color,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Stat {
  const _Stat(this.label, this.value, {this.detail, this.warn = false});
  final String label;
  final String value;
  final String? detail;
  final bool warn;
}

// Two to a row
class _StatGrid extends StatelessWidget {
  const _StatGrid({required this.stats});
  final List<_Stat> stats;

  Widget tile(BuildContext context, _Stat stat) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextFont(
          text: stat.label,
          fontSize: 13,
          textColor: mutedColor(context),
        ),
        SizedBox(height: 2),
        TextFont(
          text: stat.value,
          fontSize: 17,
          fontWeight: FontWeight.bold,
          maxLines: 2,
        ),
        if (stat.detail != null)
          TextFont(
            text: stat.detail!,
            fontSize: 12,
            maxLines: 2,
            textColor: stat.warn
                ? getColor(context, "expenseAmount")
                : mutedColor(context),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (int i = 0; i < stats.length; i += 2)
          Padding(
            padding: EdgeInsetsDirectional.only(top: i == 0 ? 0 : 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: tile(context, stats[i])),
                SizedBox(width: 12),
                Expanded(
                  child: i + 1 < stats.length
                      ? tile(context, stats[i + 1])
                      : SizedBox.shrink(),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class FundSearchPage extends StatefulWidget {
  const FundSearchPage({required this.onSelected, super.key});
  final Function(FundPrice fund) onSelected;

  @override
  State<FundSearchPage> createState() => _FundSearchPageState();
}

class _FundSearchPageState extends State<FundSearchPage> {
  static const int maxShown = 50;
  late Future<List<FundPrice>> funds = downloadFundPrices();
  String search = "";

  Widget message(IconData icon, String text, {VoidCallback? onTap}) {
    return Tappable(
      color: Colors.transparent,
      onTap: onTap,
      child: Padding(
        padding:
            const EdgeInsetsDirectional.symmetric(horizontal: 40, vertical: 40),
        child: Column(
          children: [
            Icon(icon, size: 42, color: mutedColor(context)),
            SizedBox(height: 12),
            TextFont(
              text: text,
              fontSize: 15,
              maxLines: 6,
              textAlign: TextAlign.center,
              textColor: mutedColor(context),
            ),
            if (onTap != null) ...[
              SizedBox(height: 8),
              TextFont(
                text: "tap-to-retry".tr(),
                fontSize: 15,
                fontWeight: FontWeight.bold,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget fundEntry(FundPrice fund) {
    return InvestmentCard(
      onTap: () {
        popRoute(context);
        widget.onSelected(fund);
      },
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFont(
                  text: fund.scheme,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  maxLines: 3,
                ),
                if (fund.variant != "")
                  Padding(
                    padding: const EdgeInsetsDirectional.only(top: 2),
                    child: TextFont(
                      text: fund.variant,
                      fontSize: 13,
                      maxLines: 3,
                      textColor: mutedColor(context),
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(width: 12),
          TextFont(text: navText(fund.price), fontSize: 15),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PageFramework(
      title: "find-fund".tr(),
      dragDownToDismiss: true,
      resizeToAvoidBottomInset: true,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsetsDirectional.only(
                top: 12,
                start: getHorizontalPaddingConstrained(context),
                end: getHorizontalPaddingConstrained(context)),
            child: TextInput(
              labelText: "search-fund".tr(),
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 13),
              icon: Icons.search_rounded,
              autoFocus: true,
              onChanged: (value) => setState(() => search = value),
            ),
          ),
        ),
        SliverToBoxAdapter(child: SizedBox(height: 8)),
        FutureBuilder<List<FundPrice>>(
          future: funds,
          builder: (context, snapshot) {
            // Also while trying again after an error
            if (snapshot.connectionState != ConnectionState.done) {
              return SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsetsDirectional.all(40),
                  child: Column(
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 16),
                      TextFont(
                        text: "loading-funds".tr(),
                        fontSize: 15,
                        textColor: mutedColor(context),
                      ),
                    ],
                  ),
                ),
              );
            }
            if (snapshot.hasError) {
              return SliverToBoxAdapter(
                child: message(
                  Icons.wifi_off_rounded,
                  "fund-prices-failed".tr(),
                  onTap: () => setState(() {
                    funds = downloadFundPrices(force: true);
                  }),
                ),
              );
            }
            if (search.trim() == "") {
              return SliverToBoxAdapter(
                child: message(
                    Icons.manage_search_rounded, "search-fund-hint".tr()),
              );
            }
            final List<FundPrice> found = searchFunds(snapshot.data!, search);
            if (found.isEmpty) {
              return SliverToBoxAdapter(
                child: message(Icons.search_off_rounded, "no-funds-found".tr()),
              );
            }
            final int shown = found.length > maxShown ? maxShown : found.length;
            return SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  if (index < shown) return fundEntry(found[index]);
                  return Padding(
                    padding: const EdgeInsetsDirectional.all(20),
                    child: TextFont(
                      text: "more-funds-found".tr(),
                      fontSize: 14,
                      maxLines: 3,
                      textAlign: TextAlign.center,
                      textColor: mutedColor(context),
                    ),
                  );
                },
                childCount: shown + (found.length > shown ? 1 : 0),
              ),
            );
          },
        ),
        SliverToBoxAdapter(child: SizedBox(height: 30)),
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
  late final Stream<List<InvestmentWithInvested>> investmentsStream =
      database.watchInvestmentsWithInvested();
  bool showArchived = false;

  @override
  void initState() {
    super.initState();
    refreshFundPrices();
  }

  Widget investmentEntry(BuildContext context, InvestmentWithInvested item) {
    final Investment investment = item.investment;
    final String percent = gainPercentText(item.gain, item.invested);
    return InvestmentCard(
      onTap: () => pushRoute(
          context, InvestmentPage(investmentPk: investment.investmentPk)),
      child: Row(
        children: [
          InvestmentTypeIcon(type: investment.type),
          SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFont(
                  text: investment.name,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  maxLines: 2,
                ),
                SizedBox(height: 2),
                TextFont(
                  text: "invested".tr() +
                      " " +
                      investmentMoney(
                          context, item.invested, investment.walletFk),
                  fontSize: 13,
                  maxLines: 2,
                  textColor: mutedColor(context),
                ),
              ],
            ),
          ),
          SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              TextFont(
                text: investmentMoney(context, item.value, investment.walletFk),
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
              if (percent != "")
                Padding(
                  padding: const EdgeInsetsDirectional.only(top: 2),
                  child: TextFont(
                    text: percent,
                    fontSize: 14,
                    textColor:
                        gainColor(context, item.gain) ?? mutedColor(context),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // How the total is split between the types
  Widget allocation(BuildContext context, Map<InvestmentType, double> values) {
    final double total = values.values.fold(0, (sum, value) => sum + value);
    final types =
        InvestmentType.values.where((type) => (values[type] ?? 0) > 0).toList();
    if (types.length < 2) return SizedBox.shrink();
    return InvestmentCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              for (InvestmentType type in types)
                Expanded(
                  // At least a sliver, so a small holding can still be seen
                  flex: (values[type]! / total * 1000).round().clamp(15, 1000),
                  child: Container(
                    height: 10,
                    margin: EdgeInsetsDirectional.only(
                        end: type == types.last ? 0 : 3),
                    decoration: BoxDecoration(
                      color: investmentTypeColor(context, type),
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                ),
            ],
          ),
          SizedBox(height: 12),
          Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [
              for (InvestmentType type in types)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: investmentTypeColor(context, type),
                      ),
                    ),
                    SizedBox(width: 6),
                    TextFont(
                      text: investmentTypeName(type) +
                          " " +
                          convertToPercent(values[type]! / total * 100,
                              useLessThanZero: true),
                      fontSize: 13,
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget empty(BuildContext context) {
    return Padding(
      padding:
          const EdgeInsetsDirectional.symmetric(horizontal: 35, vertical: 45),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsetsDirectional.all(22),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Theme.of(context).colorScheme.primary.withOpacity(0.12),
            ),
            child: Icon(
              investmentTypeIcon(InvestmentType.mutualFund),
              size: 44,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
          SizedBox(height: 20),
          TextFont(
            text: "investments-empty-title".tr(),
            fontSize: 20,
            fontWeight: FontWeight.bold,
            maxLines: 3,
            textAlign: TextAlign.center,
          ),
          SizedBox(height: 8),
          TextFont(
            text: "investments-empty-description".tr(),
            fontSize: 15,
            maxLines: 5,
            textAlign: TextAlign.center,
            textColor: mutedColor(context),
          ),
          SizedBox(height: 22),
          Button(
            label: "add-investment".tr(),
            onTap: () => pushRoute(context, AddInvestmentPage()),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<InvestmentWithInvested>>(
      stream: investmentsStream,
      builder: (context, snapshot) {
        final List<InvestmentWithInvested> all = snapshot.data ?? [];
        final active = all.where((item) => !item.investment.archived).toList();
        final archived = all.where((item) => item.investment.archived).toList();
        final AllWallets allWallets = Provider.of<AllWallets>(context);
        double totalValue = 0;
        double totalInvested = 0;
        final Map<InvestmentType, double> byType = {};
        for (InvestmentWithInvested item in active) {
          final double ratio = amountRatioToPrimaryCurrency(allWallets,
              allWallets.indexedByPk[item.investment.walletFk]?.currency);
          totalValue += item.value * ratio;
          totalInvested += item.invested * ratio;
          byType[item.investment.type] =
              (byType[item.investment.type] ?? 0) + item.value * ratio;
        }

        return PageFramework(
          title: "investments".tr(),
          dragDownToDismiss: true,
          actions: [
            if (all.any((item) => item.investment.priceCode != null))
              IconButton(
                padding: EdgeInsetsDirectional.all(15),
                tooltip: "refresh-price".tr(),
                icon: Icon(Icons.refresh_rounded),
                onPressed: refreshPricesWithMessage,
              ),
          ],
          floatingActionButton: all.isEmpty
              ? null
              : AnimateFABDelayed(
                  fab: AddFAB(
                    tooltip: "add-investment".tr(),
                    openPage: AddInvestmentPage(),
                  ),
                ),
          slivers: [
            if (snapshot.hasData && all.isEmpty)
              SliverToBoxAdapter(child: empty(context)),
            if (active.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: InvestmentHeadline(
                  label: "total-value".tr(),
                  value: totalValue,
                  gain: totalValue - totalInvested,
                  invested: totalInvested,
                  format: (amount) => convertToMoney(allWallets, amount),
                ),
              ),
              SliverToBoxAdapter(child: allocation(context, byType)),
            ],
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) => investmentEntry(context, active[index]),
                childCount: active.length,
              ),
            ),
            if (archived.isNotEmpty)
              SliverToBoxAdapter(
                child: Tappable(
                  color: Colors.transparent,
                  onTap: () => setState(() => showArchived = !showArchived),
                  child: Padding(
                    padding: EdgeInsetsDirectional.symmetric(
                        horizontal:
                            getHorizontalPaddingConstrained(context) + 30,
                        vertical: 14),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextFont(
                            text: "archived-investments".tr() +
                                " (" +
                                archived.length.toString() +
                                ")",
                            fontSize: 15,
                            textColor: mutedColor(context),
                          ),
                        ),
                        Icon(
                          showArchived
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          color: mutedColor(context),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (showArchived)
              SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) => Opacity(
                      opacity: 0.6,
                      child: investmentEntry(context, archived[index])),
                  childCount: archived.length,
                ),
              ),
            SliverToBoxAdapter(child: SizedBox(height: 85)),
          ],
        );
      },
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
  late final TextEditingController nameController =
      TextEditingController(text: widget.investment?.name ?? "");
  final FocusNode nameFocus = FocusNode();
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
  // Something was edited, so ask before leaving
  bool changed = false;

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

  @override
  void dispose() {
    nameController.dispose();
    nameFocus.dispose();
    super.dispose();
  }

  void edit(VoidCallback change) {
    setState(() {
      change();
      changed = true;
    });
  }

  void leave() {
    if (changed)
      discardChangesPopup(context, forceShow: true);
    else
      popRoute(context);
  }

  Future<void> save() async {
    final String name = nameController.text.trim();
    if (name == "") {
      nameFocus.requestFocus();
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

  void findFund() {
    pushRoute(
      context,
      FundSearchPage(
        onSelected: (fund) => edit(() {
          // Follow the fund, unless the name was typed by hand
          final String name = nameController.text.trim();
          if (name == "" || name == pickedFund?.scheme)
            nameController.text = fund.scheme;
          priceCode = fund.code;
          pickedFund = fund;
          price = SecurityPrice(
            priceCode: fund.code,
            name: fund.name,
            price: fund.price,
            priceDate: fund.date,
          );
        }),
      ),
    );
  }

  void valueByHand() {
    edit(() {
      // Keep what it was last worth
      if (price != null)
        currentValue = units * unitPrice(context, price!, walletFk);
      priceCode = null;
      pickedFund = null;
      price = null;
    });
  }

  Future<void> selectAccount(AllWallets allWallets) async {
    // The linked transactions are on this account
    if (hasTransactions) {
      openSnackbar(
          SnackbarMessage(title: "investment-transaction-locked".tr()));
      return;
    }
    final result = await selectWalletPopup(context,
        selectedWallet: allWallets.indexedByPk[walletFk],
        allowEditWallet: false);
    if (result is TransactionWallet) edit(() => walletFk = result.walletPk);
  }

  Widget fundCard() {
    final Color accent = Theme.of(context).colorScheme.primary;
    if (priceCode == null) {
      return InvestmentCard(
        color: accent.withOpacity(0.12),
        onTap: findFund,
        child: Row(
          children: [
            Icon(Icons.search_rounded, color: accent, size: 28),
            SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextFont(
                    text: "find-fund".tr(),
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                  TextFont(
                    text: "find-fund-description".tr(),
                    fontSize: 13,
                    maxLines: 3,
                    textColor: mutedColor(context),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: accent),
          ],
        ),
      );
    }
    return InvestmentCard(
      color: accent.withOpacity(0.12),
      padding: const EdgeInsetsDirectional.only(
          start: 16, end: 16, top: 14, bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextFont(
            text: price?.name ?? priceCode!,
            fontSize: 15,
            fontWeight: FontWeight.bold,
            maxLines: 5,
          ),
          if (price != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(top: 4),
              child: TextFont(
                text: "nav".tr() +
                    " " +
                    navText(price!.price) +
                    " \u00b7 " +
                    getWordedDateShortMore(price!.priceDate, includeYear: true),
                fontSize: 13,
                textColor: mutedColor(context),
              ),
            ),
          Wrap(
            children: [
              TextButton(onPressed: findFund, child: Text("change-fund".tr())),
              TextButton(
                  onPressed: valueByHand, child: Text("value-by-hand".tr())),
            ],
          ),
        ],
      ),
    );
  }

  Widget row(IconData icon, String label, String value, VoidCallback onTap) {
    return Tappable(
      color: Colors.transparent,
      onTap: onTap,
      child: Padding(
        padding:
            const EdgeInsetsDirectional.symmetric(horizontal: 16, vertical: 15),
        child: Row(
          children: [
            Icon(icon, size: 22, color: Theme.of(context).colorScheme.primary),
            SizedBox(width: 14),
            Expanded(
                flex: 3,
                child: TextFont(text: label, fontSize: 15, maxLines: 2)),
            SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: TextFont(
                text: value,
                fontSize: 16,
                fontWeight: FontWeight.bold,
                maxLines: 2,
                textAlign: TextAlign.end,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AllWallets allWallets = Provider.of<AllWallets>(context);
    final double value = isPriced && price != null
        ? units * unitPrice(context, price!, walletFk)
        : currentValue;
    return WillPopScope(
      onWillPop: () async {
        leave();
        return false;
      },
      child: PageFramework(
        title: widget.investment == null
            ? "add-investment".tr()
            : "edit-investment".tr(),
        dragDownToDismiss: true,
        resizeToAvoidBottomInset: true,
        onBackButton: leave,
        onDragDownToDismiss: leave,
        staticOverlay: Align(
          alignment: AlignmentDirectional.bottomCenter,
          child: SaveBottomButton(
            label: widget.investment == null
                ? "add-investment".tr()
                : "save-changes".tr(),
            onTap: save,
          ),
        ),
        listWidgets: [
          SizedBox(height: 12),
          SelectChips<InvestmentType>(
            items: InvestmentType.values,
            allowMultipleSelected: false,
            getLabel: investmentTypeName,
            getSelected: (value) => value == type,
            onSelected: (value) => edit(() => type = value),
            getAvatar: (value) => Icon(
              investmentTypeIcon(value),
              color: investmentTypeColor(context, value),
            ),
          ),
          SizedBox(height: 6),
          if (type == InvestmentType.mutualFund) fundCard(),
          SizedBox(height: 8),
          Padding(
            padding: EdgeInsetsDirectional.symmetric(
                horizontal: getHorizontalPaddingConstrained(context)),
            child: TextInput(
              labelText: "investment-name".tr(),
              controller: nameController,
              focusNode: nameFocus,
              onChanged: (_) => changed = true,
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 13),
            ),
          ),
          SizedBox(height: 8),
          InvestmentCard(
            padding: EdgeInsetsDirectional.zero,
            child: Column(
              children: [
                if (isPriced)
                  row(Icons.pie_chart_outline_rounded, "units-held".tr(),
                      unitsText(units), () {
                    enterUnits(
                      context,
                      initialUnits: units,
                      onSelected: (value) => edit(() => units = value),
                    );
                  }),
                row(Icons.payments_outlined, "opening-amount".tr(),
                    investmentMoney(context, openingAmount, walletFk), () {
                  selectInvestmentAmount(
                    context,
                    title: "opening-amount".tr(),
                    walletFk: walletFk,
                    initialAmount: openingAmount,
                    onSelected: (amount) => edit(() {
                      // A new holding is usually worth what was put in
                      if (widget.investment == null &&
                          currentValue == openingAmount) currentValue = amount;
                      openingAmount = amount;
                    }),
                  );
                }),
                if (!isPriced)
                  row(Icons.trending_up_rounded, "current-value".tr(),
                      investmentMoney(context, currentValue, walletFk), () {
                    selectInvestmentAmount(
                      context,
                      title: "current-value".tr(),
                      walletFk: walletFk,
                      initialAmount: currentValue,
                      onSelected: (amount) => edit(() => currentValue = amount),
                    );
                  }),
                row(
                  Icons.account_balance_wallet_outlined,
                  "funding-account".tr(),
                  allWallets.indexedByPk[walletFk]?.name ?? "",
                  () => selectAccount(allWallets),
                ),
              ],
            ),
          ),
          if (isPriced && price != null && units > 0)
            Padding(
              padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: 25, vertical: 6),
              child: TextFont(
                text: "current-value".tr() +
                    ": " +
                    investmentMoney(context, value, walletFk),
                fontSize: 15,
                fontWeight: FontWeight.bold,
                textAlign: TextAlign.center,
              ),
            ),
          SizedBox(height: 8),
          Padding(
            padding: EdgeInsetsDirectional.symmetric(
                horizontal: getHorizontalPaddingConstrained(context)),
            child: TextInput(
              labelText: "note".tr(),
              initialValue: note,
              minLines: 2,
              maxLines: 5,
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 13),
              onChanged: (value) {
                note = value;
                changed = true;
              },
            ),
          ),
          if (widget.investment != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(top: 8),
              child: SettingsContainerSwitch(
                title: "archive-investment".tr(),
                description: "archive-investment-description".tr(),
                icon: Icons.archive_outlined,
                initialValue: archived,
                onSwitched: (value) => edit(() => archived = value),
              ),
            ),
          SizedBox(height: 90),
        ],
      ),
    );
  }
}

class InvestmentPage extends StatefulWidget {
  const InvestmentPage({required this.investmentPk, super.key});
  final String investmentPk;

  @override
  State<InvestmentPage> createState() => _InvestmentPageState();
}

class _InvestmentPageState extends State<InvestmentPage> {
  String get investmentPk => widget.investmentPk;
  late final Stream<List<InvestmentWithInvested>> investmentsStream =
      database.watchInvestmentsWithInvested();
  late final Stream<List<Transaction>> transactionsStream =
      database.watchTransactionsOfInvestment(investmentPk);

  Future<void> changeAmount(BuildContext context, InvestmentWithInvested item,
      {required bool withdraw}) async {
    final Investment investment = item.investment;
    await selectInvestmentAmount(
      context,
      title: withdraw ? "withdraw-investment".tr() : "invest".tr(),
      walletFk: investment.walletFk,
      initialAmount: 0,
      allowZero: false,
      available: withdraw ? item.value : null,
      onSelected: (amount) async {
        if (amount == 0) return;
        if (investment.priceCode != null) {
          // An estimate, the fund statement has the exact number
          final double perUnit = item.price == null
              ? 0
              : unitPrice(context, item.price!, investment.walletFk);
          double estimate = perUnit > 0 ? amount / perUnit : 0;
          // Withdrawing everything leaves no fraction of a unit behind
          if (withdraw && amount >= item.value - 0.005) estimate = item.units;
          await enterUnits(
            context,
            initialUnits: estimate,
            allowZero: false,
            maxUnits: withdraw ? item.units : null,
            subtitle: investmentMoney(context, amount, investment.walletFk,
                    listen: false) +
                (item.price == null
                    ? ""
                    : " \u00b7 " +
                        "nav".tr() +
                        " " +
                        navText(item.price!.price)) +
                "\n" +
                "units-context".tr(),
            onSelected: (units) => database.changeInvestmentAmount(
                investmentPk, withdraw ? -amount : amount,
                units: units),
          );
          return;
        }
        // The total offered by withdraw all is rounded
        if (withdraw && amount > investment.currentValue + 0.005) {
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

  void updateValue(Investment investment) {
    selectInvestmentAmount(
      context,
      title: "update-value".tr(),
      walletFk: investment.walletFk,
      initialAmount: investment.currentValue,
      onSelected: (amount) => database.createOrUpdateInvestment(
        investment.copyWith(currentValue: amount, valueDate: DateTime.now()),
      ),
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

  List<Widget> details(BuildContext context, InvestmentWithInvested item) {
    final Investment investment = item.investment;
    final SecurityPrice? price = item.price;
    final Color accent = Theme.of(context).colorScheme.primary;
    return [
      InvestmentHeadline(
        name: investment.name,
        label: "current-value".tr(),
        value: item.value,
        gain: item.gain,
        invested: item.invested,
        format: (amount) =>
            investmentMoney(context, amount, investment.walletFk),
      ),
      Padding(
        padding: EdgeInsetsDirectional.symmetric(
            horizontal: getHorizontalPaddingConstrained(context) + 13),
        child: Row(
          children: [
            Expanded(
              child: Button(
                label: "invest".tr(),
                icon: Icons.add_rounded,
                iconColor: Theme.of(context).colorScheme.onPrimary,
                color: accent,
                textColor: Theme.of(context).colorScheme.onPrimary,
                flexibleLayout: true,
                onTap: () => changeAmount(context, item, withdraw: false),
              ),
            ),
            SizedBox(width: 10),
            Expanded(
              child: Button(
                label: "withdraw-investment".tr(),
                icon: Icons.remove_rounded,
                iconColor: accent,
                color: accent.withOpacity(0.15),
                textColor: accent,
                flexibleLayout: true,
                onTap: () => changeAmount(context, item, withdraw: true),
              ),
            ),
          ],
        ),
      ),
      SizedBox(height: 8),
      InvestmentCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _StatGrid(
              stats: [
                _Stat(
                    "net-invested".tr(),
                    investmentMoney(
                        context, item.invested, investment.walletFk)),
                if (investment.priceCode != null) ...[
                  _Stat("units-held".tr(), unitsText(item.units)),
                  _Stat(
                    "nav".tr(),
                    price == null ? "no-price-yet".tr() : navText(price.price),
                    detail: price == null
                        ? null
                        : getWordedDateShortMore(price.priceDate,
                                includeYear: true) +
                            (isPriceOutdated(price)
                                ? " \u00b7 " + "price-outdated".tr()
                                : ""),
                    warn: price != null && isPriceOutdated(price),
                  ),
                ] else
                  _Stat(
                    "value-as-of".tr(),
                    getWordedDateShortMore(investment.valueDate,
                        includeYear: true),
                  ),
                _Stat(
                  "funding-account".tr(),
                  Provider.of<AllWallets>(context)
                          .indexedByPk[investment.walletFk]
                          ?.name ??
                      "",
                ),
              ],
            ),
            for (String text in [
              if (price != null) price.name,
              if (investment.note != "") investment.note,
            ])
              Padding(
                padding: const EdgeInsetsDirectional.only(top: 14),
                child: TextFont(
                  text: text,
                  fontSize: 13,
                  maxLines: 10,
                  textColor: mutedColor(context),
                ),
              ),
          ],
        ),
      ),
      if (investment.priceCode == null)
        InvestmentCard(
          onTap: () => updateValue(investment),
          child: Row(
            children: [
              Icon(Icons.edit_note_rounded, color: accent),
              SizedBox(width: 12),
              Expanded(
                child: TextFont(
                  text: "update-value".tr(),
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: accent),
            ],
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final String pageId = "Investment" + investmentPk;
    final bool outlined = appStateSettings["outlinedIcons"];
    return StreamBuilder<List<InvestmentWithInvested>>(
      stream: investmentsStream,
      builder: (context, snapshot) {
        final InvestmentWithInvested? item = snapshot.data
            ?.where((item) => item.investment.investmentPk == investmentPk)
            .firstOrNull;
        final Investment? investment = item?.investment;
        return PageFramework(
          title: "investment".tr(),
          listID: pageId,
          dragDownToDismiss: true,
          selectedTransactionsAppBar:
              SelectedTransactionsAppBar(pageID: pageId),
          actions: [
            if (investment != null)
              CustomPopupMenuButton(
                showButtons: enableDoubleColumn(context),
                keepOutFirst: true,
                forceKeepOutFirst: true,
                items: [
                  DropdownItemMenu(
                    id: "edit-investment",
                    label: "edit-investment".tr(),
                    icon: outlined ? Icons.edit_outlined : Icons.edit_rounded,
                    action: () => pushRoute(
                        context, AddInvestmentPage(investment: investment)),
                  ),
                  if (investment.priceCode != null)
                    DropdownItemMenu(
                      id: "refresh-price",
                      label: "refresh-price".tr(),
                      icon: outlined
                          ? Icons.refresh_outlined
                          : Icons.refresh_rounded,
                      action: refreshPricesWithMessage,
                    ),
                  DropdownItemMenu(
                    id: "delete-investment",
                    label: "delete-investment".tr(),
                    icon:
                        outlined ? Icons.delete_outlined : Icons.delete_rounded,
                    action: () => delete(context, investment),
                  ),
                ],
              ),
          ],
          slivers: [
            if (item != null)
              SliverToBoxAdapter(
                child: Column(children: details(context, item)),
              ),
            StreamBuilder<List<Transaction>>(
              stream: transactionsStream,
              builder: (context, snapshot) {
                if (snapshot.data == null) return SliverToBoxAdapter();
                final List<Transaction> linked = snapshot.data!;
                if (linked.isEmpty)
                  return SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsetsDirectional.symmetric(
                          horizontal: 40, vertical: 25),
                      child: TextFont(
                        text: "no-investment-transactions".tr(),
                        fontSize: 14,
                        maxLines: 4,
                        textAlign: TextAlign.center,
                        textColor: mutedColor(context),
                      ),
                    ),
                  );
                return SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final Transaction transaction = linked[index];
                      final bool newDay = index == 0 ||
                          !DateUtils.isSameDay(linked[index - 1].dateCreated,
                              transaction.dateCreated);
                      return Column(
                        children: [
                          if (newDay)
                            Padding(
                              padding: const EdgeInsetsDirectional.only(top: 8),
                              child: DateDivider(date: transaction.dateCreated),
                            ),
                          TransactionEntry(
                            openPage: AddTransactionPage(
                              transaction: transaction,
                              routesToPopAfterDelete:
                                  RoutesToPopAfterDelete.One,
                            ),
                            transaction: transaction,
                            listID: pageId,
                          ),
                        ],
                      );
                    },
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

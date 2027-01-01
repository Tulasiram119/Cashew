// Mutual fund prices (NAV) from AMFI's daily file of every Indian scheme
// The whole file is downloaded and filtered here, so AMFI does not learn
// which funds are held

import 'dart:convert';

import 'package:budget/database/tables.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

const String fundPriceUrl = "https://portal.amfiindia.com/spages/NAVAll.txt";
const Duration fundPriceMaxAge = Duration(hours: 6);
const String lastFundPriceFetchKey = "lastFundPriceFetch";

class FundPrice {
  const FundPrice({
    required this.code,
    required this.scheme,
    required this.variant,
    required this.price,
    required this.date,
  });
  final String code;
  final String scheme;
  // The plan and option, each has its own code and price. Can be empty
  final String variant;
  String get name => variant == "" ? scheme : scheme + " - " + variant;
  final double price;
  final DateTime date;
}

const List<String> _months = [
  "jan", "feb", "mar", "apr", "may", "jun", //
  "jul", "aug", "sep", "oct", "nov", "dec",
];

// dd-MMM-yyyy with English month names
DateTime? _parseDate(String text) {
  final List<String> parts = text.split("-");
  if (parts.length != 3) return null;
  final int? day = int.tryParse(parts[0]);
  final int month = _months.indexOf(parts[1].toLowerCase()) + 1;
  final int? year = int.tryParse(parts[2]);
  if (day == null || month == 0 || year == null) return null;
  return DateTime(year, month, day);
}

// Columns are found by their header, a changed layout is rejected as a whole
List<FundPrice> parseFundPrices(String file) {
  final List<String> lines = const LineSplitter().convert(file);
  if (lines.isEmpty) throw FormatException("The price file is empty");
  final List<String> header =
      lines.first.split(";").map((h) => h.trim().toLowerCase()).toList();
  int column(String name) {
    final int index = header.indexOf(name);
    if (index == -1) throw FormatException("Missing column: " + name);
    return index;
  }

  final int code = column("scheme code");
  final int name = column("scheme name");
  final int plan = column("plan");
  final int option = column("option");
  final int price = column("net asset value");
  final int date = column("date");

  final List<FundPrice> prices = [];
  for (String line in lines.skip(1)) {
    final List<String> fields = line.split(";");
    // Category and fund house names have no separators
    if (fields.length != header.length) continue;
    final double? nav = double.tryParse(fields[price].trim());
    final DateTime? navDate = _parseDate(fields[date].trim());
    if (nav == null || nav <= 0 || !nav.isFinite || navDate == null) continue;
    prices.add(FundPrice(
      code: fields[code].trim(),
      scheme: fields[name].trim(),
      variant: [fields[plan], fields[option]]
          .map((part) => part.trim())
          .where((part) => part != "")
          .join(" - "),
      price: nav,
      date: navDate,
    ));
  }
  return prices;
}

// Every word has to appear, in any order. Names starting with the search first
List<FundPrice> searchFunds(List<FundPrice> funds, String search) {
  final String query = search.trim().toLowerCase();
  final List<String> words =
      query.split(RegExp(r"\s+")).where((word) => word != "").toList();
  if (words.isEmpty) return [];
  final List<FundPrice> first = [];
  final List<FundPrice> rest = [];
  for (FundPrice fund in funds) {
    final String name = fund.name.toLowerCase();
    if (!words.every((word) => name.contains(word))) continue;
    (name.startsWith(query) ? first : rest).add(fund);
  }
  return [...first, ...rest];
}

List<FundPrice>? _cachedPrices;
DateTime? _cachedAt;

// Throws when the file cannot be downloaded or read
Future<List<FundPrice>> downloadFundPrices(
    {http.Client? client, bool force = false}) async {
  if (!force &&
      _cachedPrices != null &&
      DateTime.now().difference(_cachedAt!) < fundPriceMaxAge) {
    return _cachedPrices!;
  }
  final Uri url = Uri.parse(fundPriceUrl);
  final http.Response response =
      await (client == null ? http.get(url) : client.get(url))
          .timeout(const Duration(seconds: 60));
  if (response.statusCode != 200) {
    throw http.ClientException(
        "Price download failed: " + response.statusCode.toString(), url);
  }
  final List<FundPrice> prices = await compute(
      parseFundPrices, utf8.decode(response.bodyBytes, allowMalformed: true));
  if (prices.isEmpty) throw FormatException("No prices in the file");
  _cachedPrices = prices;
  _cachedAt = DateTime.now();
  return prices;
}

Future<void> saveFundPrice(FundPrice price) {
  return database.createOrUpdateSecurityPrice(SecurityPrice(
    priceCode: price.code,
    name: price.name,
    price: price.price,
    priceDate: price.date,
  ));
}

// Updates the funds that are held. Returns false if it was tried and failed,
// the previous prices are then kept
Future<bool> refreshFundPrices(
    {bool force = false, http.Client? client}) async {
  try {
    final Set<String> codes = {
      for (Investment investment
          in await database.watchAllInvestments(includeArchived: true).first)
        if (investment.priceCode != null) investment.priceCode!
    };
    if (codes.isEmpty) return true;

    final DateTime? lastFetch = DateTime.tryParse(
        appStateSettings[lastFundPriceFetchKey]?.toString() ?? "");
    if (!force &&
        lastFetch != null &&
        DateTime.now().difference(lastFetch) < fundPriceMaxAge) return true;

    for (FundPrice price
        in await downloadFundPrices(client: client, force: force)) {
      if (codes.contains(price.code)) await saveFundPrice(price);
    }
    await updateSettings(lastFundPriceFetchKey, DateTime.now().toString(),
        updateGlobalState: false);
    return true;
  } catch (e) {
    print("Error getting fund prices: " + e.toString());
    return false;
  }
}

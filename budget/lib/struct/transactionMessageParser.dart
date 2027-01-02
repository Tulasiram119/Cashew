/// Pure-Dart parser for bank, UPI, card, and wallet SMS/notification messages.
///
/// Designed with zero Flutter/database dependencies so it can be unit tested
/// directly and reused from SMS capture, notification scanning, and manual tests.
class ParsedTransactionMessage {
  final double amount;
  final bool isIncome;
  final String? currencyCode;
  final String title;
  final String? accountLast4;
  final String? referenceId;
  final DateTime date;
  final String rawMessage;
  final String? sender;
  final String source; // "sms", "notification", "mail", "manual"
  final double confidence;

  const ParsedTransactionMessage({
    required this.amount,
    required this.isIncome,
    this.currencyCode,
    required this.title,
    this.accountLast4,
    this.referenceId,
    required this.date,
    required this.rawMessage,
    this.sender,
    required this.source,
    this.confidence = 0.8,
  });

  /// Builds a stable deduplication key so the same transaction captured via
  /// both SMS and notification (or inbox rescans) is only queued once.
  String buildDedupKey() {
    if (referenceId != null && referenceId!.isNotEmpty) {
      return 'ref:${referenceId!.toLowerCase()}';
    }
    final int bucket = date.millisecondsSinceEpoch ~/ (2 * 60 * 1000);
    final String dir = isIncome ? 'cr' : 'dr';
    final String amt = amount.toStringAsFixed(2);
    final String acct = accountLast4 ?? '';
    final String normTitle =
        title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final String titleKey =
        normTitle.length > 16 ? normTitle.substring(0, 16) : normTitle;
    return 'tx:$dir:$amt:$acct:$bucket:$titleKey';
  }
}

class TransactionMessageParser {
  static final RegExp _rejectPatterns = RegExp(
    r'\b('
    r'otp|one[\s-]?time[\s-]?password|verification\s+code|security\s+code|'
    r'do\s+not\s+share|don\x27t\s+share|secret\s+code|cvv|mpin|upi\s+pin|'
    r'failed|declined|unsuccessful|could\s+not\s+be\s+processed|'
    r'cannot\s+be\s+processed|insufficient\s+(?:balance|funds)|'
    r'will\s+be\s+debited|to\s+be\s+debited|is\s+due\s+on|due\s+date|'
    r'minimum\s+(?:amount\s+)?due|min\s+due|total\s+amount\s+due|'
    r'statement\s+(?:is\s+)?generated|e-statement|bill\s+generated|'
    r'pre[\s-]?approved|apply\s+now|loan\s+offer|special\s+offer|'
    r'cashback\s+up\s*to|flat\s+\d+%\s+off|congratulations|you\s+have\s+won|'
    r'has\s+requested\s+(?:rs|inr|₹|\$|money)|payment\s+request|'
    r'mandate\s+(?:created|registered|updated)|autopay\s+(?:created|set\s+up)|'
    r'login\s+alert|password\s+(?:changed|reset)|recharge\s+plan'
    r')\b',
    caseSensitive: false,
  );

  static final RegExp _debitKeywords = RegExp(
    r'\b('
    r'debited|debit|spent|paid|sent|withdrawn|withdrawal|purchase\s+of|'
    r'purchased|charged|deducted|transferred\s+to|trf\s+to|payment\s+of|'
    r'txn\s+of|transaction\s+of|used\s+for|used\s+at|using\s+your\s+(?:[a-z0-9\s\-]{0,30}\s+)?card|'
    r'you\s+paid|paid\s+to'
    r')\b',
    caseSensitive: false,
  );

  static final RegExp _creditKeywords = RegExp(
    r'\b('
    r'credited|credit|received|deposited|refunded|refund|cashback|'
    r'reversed|reversal|salary|interest\s+credited|you\s+received|'
    r'received\s+from|added\s+to\s+your'
    r')\b',
    caseSensitive: false,
  );

  // Strip trailing balance / limit clauses so we never pick "Avl Bal Rs 50,000"
  // as the transaction amount.
  static final RegExp _balanceClauseRegex = RegExp(
    r'(?:avl\.?\s*(?:bal|balance|lmt|limit)|available\s+(?:bal|balance|limit)|'
    r'total\s+(?:bal|balance)|clear\s+(?:bal|balance)|current\s+(?:bal|balance)|'
    r'updated\s+(?:bal|balance)|net\s+bal(?:ance)?|closing\s+bal(?:ance)?|'
    r'clr\s+bal|bal(?:ance)?\s*[:\-]|lmt\s*[:\-]|remaining\s+limit)'
    r'[\s\S]*$',
    caseSensitive: false,
  );

  // Currency-prefixed amount: Rs. 1,250.50 | INR 500 | ₹1,25,000 | $42.50 | ₹*80.00
  static final RegExp _currencyAmountRegex = RegExp(
    r'(₹|rs\.?|inr|usd|\$|eur|€|gbp|£|aed|sgd|cad|aud)[\s*]*([0-9][0-9,]*(?:\.[0-9]{1,2})?)',
    caseSensitive: false,
  );

  // Amount followed by currency: 500.00 INR | 250 Rs
  static final RegExp _amountCurrencyRegex = RegExp(
    r'([0-9][0-9,]*(?:\.[0-9]{1,2})?)\s*(inr|rs\.?|usd|eur|gbp|aed|sgd|cad|aud)\b',
    caseSensitive: false,
  );

  // Fallback for bank messages without currency prefix, e.g. "debited by 250.0"
  static final RegExp _verbAmountRegex = RegExp(
    r'(?:debited|credited|spent|paid|sent|withdrawn|refunded|deposited|deducted)'
    r'\s+(?:by|for|with|of)?\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)\b',
    caseSensitive: false,
  );

  static final RegExp _accountLast4Regex = RegExp(
    r'(?:a/c|acct?|account|card)\s*(?:no\.?|number|ending(?:\s+with|\s+in)?|xx+|\*+|\.\.\.|x)?[\s:\-\*xX\.]*([0-9]{3,4})\b',
    caseSensitive: false,
  );

  static final RegExp _referenceIdRegex = RegExp(
    r'(?:upi\s*(?:ref(?:\s*no\.?)?)?|ref(?:\s*no\.?|erence(?:\s*id|\s*no\.?)?)?|'
    r'utr(?:\s*no\.?)?|rrn|txn\s*(?:id|no\.?)?|imps\s*ref|'
    r'transaction\s*(?:id|no\.?)|reference\s*number|transaction\s*number)'
    // The digit keeps words such as "transaction" from being read as the id
    r'(?:\s+is)?[:\s#\-]*(?=[A-Za-z]*[0-9])([A-Za-z0-9]{8,22})\b',
    caseSensitive: false,
  );

  static final List<RegExp> _merchantPatterns = [
    // "Info: UPI/123456/Swiggy" or "UPI/P2M/123456/Zomato"
    RegExp(r'upi/(?:p2[mp]/)?\d+/([A-Za-z0-9][A-Za-z0-9\s&\.\-_]{1,35})',
        caseSensitive: false),
    // "; AMAZON PAY credited" (ICICI style)
    RegExp(r';\s*([A-Za-z0-9][A-Za-z0-9\s&\.\-_\*]{1,35}?)\s+(?:credited|debited)\b',
        caseSensitive: false),
    // "trf to ZOMATO" / "paid to Chai Point" / "sent to SWIGGY"
    RegExp(
        r'(?:trf\s+to|transferred\s+to|paid\s+to|sent\s+to|transfer\s+to|to\s+vpa|to\s+merchant)\s+([A-Za-z0-9][A-Za-z0-9\s&\.\-_@\*]{1,40}?)(?=\s+(?:on|via|ref|refno|upi|from|avl|bal|call|not\s+you|if\s+not|date)\b|[.,;\n]|$)',
        caseSensitive: false),
    // "at STARBUCKS on ..." / "at UBER *TRIP"
    RegExp(
        r'\bat\s+([A-Za-z0-9][A-Za-z0-9\s&\.\-_\*]{1,40}?)(?=\s+(?:on|via|ref|refno|upi|from|avl|bal|call|not\s+you|if\s+not|for|using|with|date)\b|[.,;\n]|$)',
        caseSensitive: false),
    // "from ACME CORP" / "received from Rahul Sharma" / "by IMPS from ACME CORP"
    RegExp(
        r'(?:received\s+from|from)\s+([A-Za-z][A-Za-z0-9\s&\.\-_@]{1,40}?)(?=\s+(?:on|via|ref|refno|upi|to|avl|bal|call|not\s+you|if\s+not|date|in|into)\b|[.,;\n]|$)',
        caseSensitive: false),
    // "To SWIGGY On 22/12/26"
    RegExp(
        r'\bto\s+([A-Za-z][A-Za-z0-9\s&\.\-_@\*]{1,35}?)(?=\s+(?:on|via|ref|refno|upi|from|avl|bal|call|not\s+you|if\s+not|date)\b|[.,;\n]|$)',
        caseSensitive: false),
  ];

  static final RegExp _ignoredMerchantWords = RegExp(
    r'^(?:your|a/c|acct|account|bank|card|wallet|hdfc|icici|sbi|axis|kotak|'
    r'upi|imps|neft|rtgs|vpa|rs|inr|usd|eur|gbp|self|beneficiary|merchant)$',
    caseSensitive: false,
  );

  // Names of banks and payment apps that do not have "bank" in them
  static final RegExp _bankNames = RegExp(
    r'bank|\b(?:hdfc|icici|sbi|axis|kotak|idfc|indusind|pnb|rbl|hsbc|citi|'
    r'amex|american\s+express|onecard|paytm|phonepe|bhim|slice|jupiter)\b',
    caseSensitive: false,
  );

  /// Whether a mail is from a bank, other senders also write about payments.
  /// [extraSenders] is a comma separated list of names set by the user.
  static bool isBankSender(String sender, {String extraSenders = ''}) {
    if (_bankNames.hasMatch(sender)) return true;
    final String lowerSender = sender.toLowerCase();
    return extraSenders
        .split(',')
        .map((e) => e.trim().toLowerCase())
        .any((e) => e.isNotEmpty && lowerSender.contains(e));
  }

  // Where the text about the transaction ends in a mail. What follows can
  // mention OTPs or other amounts that are not about this transaction.
  static final RegExp _mailFooterRegex = RegExp(
    r'\b(?:if\s+you\s+(?:have\s+any|did\s+not|have\s+not)|in\s+case\s+you\s+have\s+not|'
    r'(?:warm|best|kind)?\s*regards\b|thank\s+you\s+for\s+banking|contact\s+us|'
    r'(?:please\s+)?(?:do\s+not|don\x27t|never)\s+share)[\s\S]*$',
    caseSensitive: false,
  );

  static String removeMailFooter(String text) =>
      text.replaceFirst(_mailFooterRegex, '').trim();

  /// Attempts to parse a transaction from [message]. Returns `null` when the
  /// message does not look like a completed financial debit/credit alert.
  static ParsedTransactionMessage? parse(
    String message, {
    String? sender,
    DateTime? timestamp,
    String source = 'sms',
  }) {
    final String normalized =
        message.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalized.length < 10) return null;

    // 1. Reject OTPs, failures, reminders, promos, and payment requests.
    if (_rejectPatterns.hasMatch(normalized)) {
      return null;
    }

    // 2. Strip balance/limit suffixes so amounts & keywords reflect the txn.
    final String withoutBalance =
        normalized.replaceFirst(_balanceClauseRegex, '').trim();
    final String searchArea =
        withoutBalance.isNotEmpty ? withoutBalance : normalized;

    // 3. Determine direction (debit vs credit) from the primary account clause.
    final bool? isIncome = _detectDirection(searchArea);
    if (isIncome == null) return null;

    // 4. Extract amount & currency.
    final _AmountMatch? amountMatch = _extractAmount(searchArea);
    if (amountMatch == null || amountMatch.amount <= 0) return null;

    // 5. Extract metadata.
    final String? accountLast4 = _extractAccountLast4(normalized);
    final String? referenceId = _extractReferenceId(normalized);
    final String title = _extractTitle(searchArea, isIncome: isIncome);

    // 6. Score confidence (higher when currency, account/ref, and merchant exist).
    double confidence = 0.55;
    if (amountMatch.currencyCode != null) confidence += 0.15;
    if (accountLast4 != null) confidence += 0.1;
    if (referenceId != null) confidence += 0.1;
    if (title != _fallbackTitle(isIncome)) confidence += 0.1;
    if (confidence > 1.0) confidence = 1.0;

    return ParsedTransactionMessage(
      amount: amountMatch.amount,
      isIncome: isIncome,
      currencyCode: amountMatch.currencyCode,
      title: title,
      accountLast4: accountLast4,
      referenceId: referenceId,
      date: timestamp ?? DateTime.now(),
      rawMessage: message.trim(),
      sender: sender,
      source: source,
      confidence: confidence,
    );
  }

  static bool? _detectDirection(String text) {
    // Prefer the primary clause before ";" — e.g. ICICI formats say:
    // "Acct XX5678 debited for Rs 1,299; AMAZON PAY credited."
    final String primaryClause = text.split(';').first;
    final bool? primaryResult = _firstDirectionIn(primaryClause);
    if (primaryResult != null) return primaryResult;

    return _firstDirectionIn(text);
  }

  static bool? _firstDirectionIn(String text) {
    final RegExpMatch? debitMatch = _debitKeywords.firstMatch(text);
    final RegExpMatch? creditMatch = _creditKeywords.firstMatch(text);

    if (debitMatch == null && creditMatch == null) return null;
    if (debitMatch != null && creditMatch == null) return false;
    if (creditMatch != null && debitMatch == null) return true;

    // Both appear: pick whichever describes the account action earliest.
    return creditMatch!.start < debitMatch!.start;
  }

  static _AmountMatch? _extractAmount(String text) {
    final RegExpMatch? currencyFirst = _currencyAmountRegex.firstMatch(text);
    if (currencyFirst != null) {
      final double? parsed = _parseAmountNumber(currencyFirst.group(2));
      if (parsed != null && parsed > 0) {
        return _AmountMatch(
          amount: parsed,
          currencyCode: _normalizeCurrency(currencyFirst.group(1)),
        );
      }
    }

    final RegExpMatch? amountFirst = _amountCurrencyRegex.firstMatch(text);
    if (amountFirst != null) {
      final double? parsed = _parseAmountNumber(amountFirst.group(1));
      if (parsed != null && parsed > 0) {
        return _AmountMatch(
          amount: parsed,
          currencyCode: _normalizeCurrency(amountFirst.group(2)),
        );
      }
    }

    final RegExpMatch? verbAmount = _verbAmountRegex.firstMatch(text);
    if (verbAmount != null) {
      final double? parsed = _parseAmountNumber(verbAmount.group(1));
      if (parsed != null && parsed > 0) {
        return _AmountMatch(amount: parsed, currencyCode: null);
      }
    }

    return null;
  }

  static double? _parseAmountNumber(String? raw) {
    if (raw == null) return null;
    final String cleaned = raw.replaceAll(',', '').trim();
    return double.tryParse(cleaned);
  }

  static String? _normalizeCurrency(String? raw) {
    if (raw == null) return null;
    final String token = raw.toLowerCase().replaceAll('.', '').trim();
    switch (token) {
      case '₹':
      case 'rs':
      case 'inr':
        return 'INR';
      case r'$':
      case 'usd':
        return 'USD';
      case '€':
      case 'eur':
        return 'EUR';
      case '£':
      case 'gbp':
        return 'GBP';
      case 'aed':
        return 'AED';
      case 'sgd':
        return 'SGD';
      case 'cad':
        return 'CAD';
      case 'aud':
        return 'AUD';
      default:
        return token.toUpperCase();
    }
  }

  static String? _extractAccountLast4(String text) {
    final RegExpMatch? match = _accountLast4Regex.firstMatch(text);
    return match?.group(1);
  }

  static String? _extractReferenceId(String text) {
    final RegExpMatch? match = _referenceIdRegex.firstMatch(text);
    return match?.group(1);
  }

  static String _extractTitle(String text, {required bool isIncome}) {
    for (final RegExp pattern in _merchantPatterns) {
      final Iterable<RegExpMatch> matches = pattern.allMatches(text);
      for (final RegExpMatch match in matches) {
        final String candidate = _cleanTitle(match.group(1) ?? '');
        if (candidate.isEmpty) continue;
        if (_ignoredMerchantWords.hasMatch(candidate)) continue;
        if (candidate.toLowerCase().startsWith('your ')) continue;
        if (candidate.toLowerCase().startsWith('a/c')) continue;
        if (candidate.toLowerCase().startsWith('acct')) continue;
        if (RegExp(r'^[\d\s\*\.\-]+$').hasMatch(candidate)) continue;
        return candidate;
      }
    }
    return _fallbackTitle(isIncome);
  }

  static String _cleanTitle(String raw) {
    String cleaned = raw.trim();
    // Strip UPI handles down to readable local part if present, e.g. swiggy@okaxis -> Swiggy
    if (cleaned.contains('@')) {
      cleaned = cleaned.split('@').first;
    }
    cleaned = cleaned.replaceAll(RegExp(r'[\.\,\;\:\-\s]+$'), '');
    cleaned = cleaned.replaceAll(RegExp(r'^[\.\,\;\:\-\s]+'), '');
    cleaned = cleaned.replaceAll(RegExp(r'\s+'), ' ');
    // Remove common trailing noise words
    cleaned = cleaned.replaceFirst(
      RegExp(r'\s+(?:info|ref|refno|date|not|if|call|bal|avl|for|on|via)$',
          caseSensitive: false),
      '',
    );
    if (cleaned.length < 2) return '';
    if (cleaned.length > 40) {
      cleaned = cleaned.substring(0, 40).trim();
    }
    return _toDisplayCase(cleaned);
  }

  static const Set<String> _keepUpperAcronyms = {
    'UPI',
    'IMPS',
    'NEFT',
    'RTGS',
    'ATM',
    'EMI',
    'SBI',
    'KFC',
    'BP',
    'HP',
    'LIC',
    'PVR',
    'BMW',
    'JIO',
  };

  static String _toDisplayCase(String text) {
    return text.split(' ').map((word) {
      if (word.isEmpty) return word;
      if (_keepUpperAcronyms.contains(word.toUpperCase()) &&
          word == word.toUpperCase()) {
        return word;
      }
      return word[0].toUpperCase() + word.substring(1).toLowerCase();
    }).join(' ');
  }

  static String _fallbackTitle(bool isIncome) {
    return isIncome ? 'Bank Credit' : 'Bank Debit';
  }
}

class _AmountMatch {
  final double amount;
  final String? currencyCode;

  const _AmountMatch({required this.amount, this.currencyCode});
}

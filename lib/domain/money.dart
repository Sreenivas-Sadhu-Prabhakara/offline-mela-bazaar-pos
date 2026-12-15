/// Money handling for the stall register.
///
/// Every amount in this app is a whole number of **minor units** held in an
/// `int` — paise for Indian rupees, centavos for Philippine pesos. Integers are
/// used instead of `double` because a till is a money record: a day of sales
/// added up in binary floating point drifts, and a drawer that is one centavo
/// off at the day close is a drawer nobody trusts.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

/// How a currency groups the digits to the left of the decimal point.
enum DigitGrouping {
  /// Last three digits, then groups of two: `12,34,567`.
  indian,

  /// Groups of three: `1,234,567`.
  western,
}

/// The two currencies this register supports.
///
/// Both have 100 minor units to one major unit.
enum Currency {
  inr('INR', '₹', DigitGrouping.indian),
  php('PHP', '₱', DigitGrouping.western);

  const Currency(this.code, this.symbol, this.grouping);

  /// ISO 4217 code, e.g. `INR`.
  final String code;

  /// Display symbol, e.g. `₹`.
  final String symbol;

  /// Digit grouping convention used when formatting.
  final DigitGrouping grouping;

  /// Minor units in one major unit. 100 for both supported currencies.
  static const int minorUnitsPerMajor = 100;

  /// Parses a stored currency code, falling back to [Currency.inr].
  static Currency fromCode(String? code) {
    for (final c in Currency.values) {
      if (c.code == code) return c;
    }
    return Currency.inr;
  }
}

/// The largest amount a single line or sale may hold, in minor units:
/// ₹/₱ 1,00,00,000.
///
/// A stall at a mela does not take a crore in one sale; a number that big is a
/// slipped finger. The cap also keeps the tax arithmetic far away from the
/// edges of a 64-bit int.
const int maxAmountMinor = 1000000000;

/// The most of one item that can go on one line.
const int maxQty = 9999;

/// One basis point is one hundredth of one percent; 10000 bps = 100%.
///
/// Tax and discount rates are held in basis points for the same reason
/// amounts are held in minor units: so no step of the arithmetic is ever a
/// `double`.
const int bpsPerWhole = 10000;

/// Multiplies [value] by [numerator] and divides by [denominator], rounding
/// half away from zero, entirely in integers.
///
/// This is the only rounding in the app. Every percentage — a tax rate, a
/// discount — goes through it, so there is one documented rule for which way a
/// half-paise goes, and no step of the arithmetic ever becomes a `double`.
int mulDivRound(int value, int numerator, int denominator) {
  assert(denominator > 0, 'denominator must be positive');
  final product = value * numerator;
  final negative = product < 0;
  final abs = negative ? -product : product;
  final rounded = (abs + denominator ~/ 2) ~/ denominator;
  return negative ? -rounded : rounded;
}

/// Groups [digits] (a string of `0`-`9` only) according to [grouping].
String groupDigits(String digits, DigitGrouping grouping) {
  if (digits.length <= 3) return digits;
  switch (grouping) {
    case DigitGrouping.western:
      return _groupFromRight(digits, 3);
    case DigitGrouping.indian:
      final last3 = digits.substring(digits.length - 3);
      final rest = digits.substring(0, digits.length - 3);
      return '${_groupFromRight(rest, 2)},$last3';
  }
}

String _groupFromRight(String digits, int size) {
  final out = <String>[];
  var end = digits.length;
  while (end > size) {
    out.insert(0, digits.substring(end - size, end));
    end -= size;
  }
  out.insert(0, digits.substring(0, end));
  return out.join(',');
}

/// Formats [minor] minor units for display, e.g. `₹1,200` or `₱200.50`.
///
/// The fractional part is shown only when it is non-zero, because stall prices
/// are overwhelmingly whole rupees and pesos. A negative amount keeps its
/// minus sign.
String formatMoney(int minor, Currency currency, {bool withSymbol = true}) {
  final negative = minor < 0;
  final abs = negative ? -minor : minor;
  final major = abs ~/ Currency.minorUnitsPerMajor;
  final frac = abs % Currency.minorUnitsPerMajor;
  final body = StringBuffer()
    ..write(groupDigits(major.toString(), currency.grouping));
  if (frac != 0) {
    body.write('.');
    body.write(frac.toString().padLeft(2, '0'));
  }
  final symbol = withSymbol ? currency.symbol : '';
  return '${negative ? '-' : ''}$symbol$body';
}

/// Formats the size of [minor] without a sign, e.g. `₹50` for `-5000`.
String formatMoneyAbs(int minor, Currency currency, {bool withSymbol = true}) =>
    formatMoney(minor < 0 ? -minor : minor, currency, withSymbol: withSymbol);

/// Renders [minor] for a text field the stallholder is about to edit: `200`
/// when the amount is whole, `200.50` when it is not.
///
/// No symbol and no grouping, so whatever comes back out of the field can be
/// read straight back by [parseMoney].
String minorToInputString(int minor) {
  final negative = minor < 0;
  final abs = negative ? -minor : minor;
  final major = abs ~/ Currency.minorUnitsPerMajor;
  final frac = abs % Currency.minorUnitsPerMajor;
  final body = frac == 0
      ? '$major'
      : '$major.${frac.toString().padLeft(2, '0')}';
  return '${negative ? '-' : ''}$body';
}

/// Formats [minor] with grouping and **always** two decimal places, e.g.
/// `3,150.00`, for a column on a receipt.
///
/// A receipt shows the paise even when they are zero: the columns line up, and
/// a customer reading `450.00` next to `3,150.00` can see at a glance that the
/// decimal point has not moved.
String formatMoneyExact(
  int minor,
  Currency currency, {
  bool withSymbol = false,
}) {
  final negative = minor < 0;
  final abs = negative ? -minor : minor;
  final major = abs ~/ Currency.minorUnitsPerMajor;
  final frac = (abs % Currency.minorUnitsPerMajor).toString().padLeft(2, '0');
  final grouped = groupDigits(major.toString(), currency.grouping);
  final symbol = withSymbol ? currency.symbol : '';
  return '${negative ? '-' : ''}$symbol$grouped.$frac';
}

/// Renders [minor] as a plain decimal string such as `200.00`, for a receipt
/// column or an export file a spreadsheet has to read back as a number.
String minorToDecimalString(int minor) {
  final negative = minor < 0;
  final abs = negative ? -minor : minor;
  final major = abs ~/ Currency.minorUnitsPerMajor;
  final frac = (abs % Currency.minorUnitsPerMajor).toString().padLeft(2, '0');
  return '${negative ? '-' : ''}$major.$frac';
}

/// Reads an amount typed into a field and returns it in minor units, or `null`
/// if [raw] is not a usable number.
///
/// Accepts `200`, `1,200`, `₹200`, `₱200.50`, `200/-`. At most two decimal
/// places are kept; a longer fraction is **rejected rather than rounded**, so
/// a typo in a price never becomes a quietly different price. Anything over
/// [maxAmountMinor] is rejected too.
int? parseMoney(String raw) {
  var s = raw.trim();
  if (s.isEmpty) return null;
  for (final symbol in const <String>['₹', '₱', 'Rs.', 'Rs', 'P', '\$']) {
    if (s.startsWith(symbol)) {
      s = s.substring(symbol.length);
      break;
    }
  }
  if (s.endsWith('/-')) s = s.substring(0, s.length - 2);
  s = s.replaceAll(',', '').replaceAll(' ', '').trim();
  if (s.isEmpty) return null;

  final match = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(s);
  if (match == null) return null;

  final major = int.tryParse(match.group(1)!);
  if (major == null) return null; // absurdly long digit run
  if (major > maxAmountMinor ~/ Currency.minorUnitsPerMajor) return null;
  final fracText = match.group(2);
  final frac = fracText == null ? 0 : int.parse(fracText.padRight(2, '0'));
  return major * Currency.minorUnitsPerMajor + frac;
}

/// Reads a tax or discount percentage typed into a field and returns it in
/// **basis points** (hundredths of a percent): `5` → 500, `12.5` → 1250.
///
/// Rates live as integer basis points for the same reason amounts live as
/// minor units. Two decimal places of a percent is more precision than any
/// published GST or VAT rate needs.
int? parseRateBps(String raw) {
  final s = raw.trim().replaceAll('%', '').replaceAll(' ', '');
  if (s.isEmpty) return null;
  final match = RegExp(r'^(\d{1,3})(?:\.(\d{1,2}))?$').firstMatch(s);
  if (match == null) return null;
  final whole = int.parse(match.group(1)!);
  if (whole > 100) return null;
  final fracText = match.group(2);
  final frac = fracText == null ? 0 : int.parse(fracText.padRight(2, '0'));
  final bps = whole * 100 + frac;
  return bps > 10000 ? null : bps;
}

/// Renders basis points as a percentage for display: 500 → `5%`, 1250 →
/// `12.5%`.
String formatRateBps(int bps) {
  final whole = bps ~/ 100;
  final frac = bps % 100;
  if (frac == 0) return '$whole%';
  final text = frac % 10 == 0
      ? '${frac ~/ 10}'
      : frac.toString().padLeft(2, '0');
  return '$whole.$text%';
}

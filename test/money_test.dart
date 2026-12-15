import 'package:flutter_test/flutter_test.dart';
import 'package:mela_pos/domain/money.dart';

void main() {
  group('mulDivRound', () {
    test('rounds half away from zero', () {
      expect(mulDivRound(5, 1, 2), 3); // 2.5 -> 3
      expect(mulDivRound(-5, 1, 2), -3); // -2.5 -> -3
      expect(mulDivRound(7, 1, 2), 4); // 3.5 -> 4
      expect(mulDivRound(4, 1, 2), 2); // exact
    });

    test('is exact when the division is exact', () {
      expect(mulDivRound(50000, 1200, 10000), 6000);
      expect(mulDivRound(0, 1200, 10000), 0);
    });

    test('a percentage of a big amount stays an integer', () {
      // 5% of ₹9,99,999.99 — nothing here is ever a double.
      expect(mulDivRound(99999999, 500, 10000), 5000000);
    });
  });

  group('formatMoney', () {
    test('groups Indian digits in lakhs', () {
      expect(formatMoney(123456700, Currency.inr), '₹12,34,567');
      expect(formatMoney(100000, Currency.inr), '₹1,000');
      expect(formatMoney(99900, Currency.inr), '₹999');
    });

    test('groups Philippine digits in thousands', () {
      expect(formatMoney(123456700, Currency.php), '₱1,234,567');
    });

    test('shows paise only when there are any', () {
      expect(formatMoney(20000, Currency.inr), '₹200');
      expect(formatMoney(20050, Currency.inr), '₹200.50');
      expect(formatMoney(20005, Currency.inr), '₹200.05');
    });

    test('keeps the minus sign and can drop it', () {
      expect(formatMoney(-5000, Currency.inr), '-₹50');
      expect(formatMoneyAbs(-5000, Currency.inr), '₹50');
    });

    test('decimal strings always carry two places, for a spreadsheet', () {
      expect(minorToDecimalString(20000), '200.00');
      expect(minorToDecimalString(20050), '200.50');
      expect(minorToDecimalString(-5), '-0.05');
      expect(minorToDecimalString(0), '0.00');
    });

    test('input strings round-trip through the parser', () {
      for (final minor in <int>[0, 1, 99, 100, 20050, 123456700]) {
        expect(parseMoney(minorToInputString(minor)), minor);
      }
    });
  });

  group('parseMoney', () {
    test('reads the shapes a stall types or sees on a tag', () {
      expect(parseMoney('200'), 20000);
      expect(parseMoney('1,200'), 120000);
      expect(parseMoney('₹200'), 20000);
      expect(parseMoney('₱200.50'), 20050);
      expect(parseMoney('Rs 200'), 20000);
      expect(parseMoney('200/-'), 20000);
      expect(parseMoney(' 200 '), 20000);
      expect(parseMoney('0.05'), 5);
    });

    test('rejects a fraction it would have to round', () {
      // Three decimals is a typo, not a price. Rounding it would quietly
      // charge something other than what was typed.
      expect(parseMoney('200.555'), isNull);
    });

    test('rejects nonsense and absurd amounts', () {
      expect(parseMoney(''), isNull);
      expect(parseMoney('abc'), isNull);
      expect(parseMoney('-200'), isNull);
      expect(parseMoney('2 0 0'), 20000); // spaces are stripped
      expect(parseMoney('99999999999999'), isNull);
    });
  });

  group('rates in basis points', () {
    test('reads whole and fractional percentages', () {
      expect(parseRateBps('5'), 500);
      expect(parseRateBps('12'), 1200);
      expect(parseRateBps('12.5'), 1250);
      expect(parseRateBps('0'), 0);
      expect(parseRateBps('18 %'), 1800);
    });

    test('refuses a rate above 100% or that is not a number', () {
      expect(parseRateBps('101'), isNull);
      expect(parseRateBps('abc'), isNull);
      expect(parseRateBps(''), isNull);
    });

    test('formats back for display', () {
      expect(formatRateBps(0), '0%');
      expect(formatRateBps(500), '5%');
      expect(formatRateBps(1250), '12.5%');
      expect(formatRateBps(1205), '12.05%');
    });

    test('round-trips every rate a stall might enter', () {
      for (final bps in <int>[0, 25, 250, 500, 1200, 1250, 1800, 2800, 10000]) {
        expect(parseRateBps(formatRateBps(bps).replaceAll('%', '')), bps);
      }
    });
  });
}

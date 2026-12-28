import 'package:flutter_test/flutter_test.dart';
import 'package:mela_pos/domain/tax.dart';

void main() {
  group('a saved rate from an ended GST slab', () {
    test('12% and 28% under GST are flagged with the change date', () {
      for (final bps in <int>[1200, 2800]) {
        final note = staleGstRateNote(TaxRegime.gstIndia, bps);
        expect(note, isNotNull);
        expect(note, contains('22 September 2025'));
        expect(note, contains('${bps ~/ 100}%'));
      }
    });
    test('current slabs, other regimes and a zero default are not', () {
      for (final bps in <int>[0, 300, 500, 1800, 4000]) {
        expect(staleGstRateNote(TaxRegime.gstIndia, bps), isNull);
      }
      expect(staleGstRateNote(TaxRegime.vatPhilippines, 1200), isNull);
      expect(staleGstRateNote(TaxRegime.none, 1200), isNull);
    });
    test('the arithmetic at 5%: Rs 900 inclusive is 857.14 + 42.86', () {
      // the docs worked example, two vases at Rs 450, HSN 6912
      final split = splitTax(
        amount: 90000,
        rateBps: 500,
        mode: PriceMode.inclusive,
        regime: TaxRegime.gstIndia,
      );
      expect(split.net, 85714);
      expect(split.tax, 4286);
      expect(split.cgst, 2143);
      expect(split.sgst, 2143);
    });
  });

  group('no regime', () {
    test('charges nothing and shows nothing, whatever the rate says', () {
      final split = splitTax(
        amount: 50000,
        rateBps: 1200,
        mode: PriceMode.inclusive,
        regime: TaxRegime.none,
      );
      expect(split.net, 50000);
      expect(split.tax, 0);
      expect(split.gross, 50000);
    });
  });

  group('tax-inclusive pricing', () {
    test('backs the tax out of the price on the tag', () {
      // ₹500 on the tag at 12% GST: taxable 446.43, tax 53.57.
      final split = splitTax(
        amount: 50000,
        rateBps: 1200,
        mode: PriceMode.inclusive,
        regime: TaxRegime.gstIndia,
      );
      expect(split.gross, 50000, reason: 'the customer pays the tag price');
      expect(split.net, 44643);
      expect(split.tax, 5357);
      expect(split.net + split.tax, split.gross);
    });

    test('gross is untouched for every rate, so the tag is always honest', () {
      for (final rate in <int>[0, 25, 250, 500, 1200, 1800, 2800]) {
        final split = splitTax(
          amount: 49999,
          rateBps: rate,
          mode: PriceMode.inclusive,
          regime: TaxRegime.gstIndia,
        );
        expect(split.gross, 49999);
        expect(split.net + split.tax, 49999);
      }
    });
  });

  group('tax-exclusive pricing', () {
    test('adds the tax on top', () {
      final split = splitTax(
        amount: 50000,
        rateBps: 1200,
        mode: PriceMode.exclusive,
        regime: TaxRegime.gstIndia,
      );
      expect(split.net, 50000);
      expect(split.tax, 6000);
      expect(split.gross, 56000);
    });

    test('rounds the tax half up, in integers', () {
      // 5% of ₹100.50 is ₹5.025 -> 5.03
      final split = splitTax(
        amount: 10050,
        rateBps: 500,
        mode: PriceMode.exclusive,
        regime: TaxRegime.vatPhilippines,
      );
      expect(split.tax, 503);
      expect(split.gross, 10553);
    });
  });

  group('the GST split', () {
    test('CGST and SGST always add back to the tax, odd paise included', () {
      // A tax of an odd number of paise cannot be halved exactly; the
      // remainder must not vanish.
      for (final amount in <int>[1, 7, 99, 333, 49999, 123457]) {
        final split = splitTax(
          amount: amount,
          rateBps: 1800,
          mode: PriceMode.inclusive,
          regime: TaxRegime.gstIndia,
        );
        expect(
          split.cgst + split.sgst,
          split.tax,
          reason: 'halves of ${split.tax} on an amount of $amount',
        );
        expect(split.igst, 0);
        expect((split.sgst - split.cgst).abs() <= 1, isTrue);
      }
    });

    test('an inter-state sale is all IGST and never split', () {
      final split = splitTax(
        amount: 50000,
        rateBps: 1200,
        mode: PriceMode.inclusive,
        regime: TaxRegime.gstIndia,
        interState: true,
      );
      expect(split.igst, split.tax);
      expect(split.cgst, 0);
      expect(split.sgst, 0);
    });

    test('inter-state or not, the customer pays the same', () {
      final home = splitTax(
        amount: 50000,
        rateBps: 1200,
        mode: PriceMode.inclusive,
        regime: TaxRegime.gstIndia,
      );
      final away = splitTax(
        amount: 50000,
        rateBps: 1200,
        mode: PriceMode.inclusive,
        regime: TaxRegime.gstIndia,
        interState: true,
      );
      expect(away.gross, home.gross);
      expect(away.tax, home.tax);
    });

    test('a Philippine receipt carries one VAT figure, not a split', () {
      final split = splitTax(
        amount: 50000,
        rateBps: 1200,
        mode: PriceMode.inclusive,
        regime: TaxRegime.vatPhilippines,
      );
      expect(split.tax, 5357);
      expect(split.cgst, 0);
      expect(split.sgst, 0);
      expect(split.igst, 0);
    });
  });

  group('adding splits up', () {
    test('a total is the sum of its lines, component by component', () {
      final a = splitTax(
        amount: 50000,
        rateBps: 1200,
        mode: PriceMode.inclusive,
        regime: TaxRegime.gstIndia,
      );
      final b = splitTax(
        amount: 12500,
        rateBps: 1200,
        mode: PriceMode.inclusive,
        regime: TaxRegime.gstIndia,
      );
      final total = a.plus(b);
      expect(total.gross, 62500);
      expect(total.net, a.net + b.net);
      expect(total.tax, a.tax + b.tax);
      expect(total.cgst + total.sgst, total.tax);
      expect(total.net + total.tax, total.gross);
    });

    test('negating a split flips every component', () {
      final split = splitTax(
        amount: 50000,
        rateBps: 1200,
        mode: PriceMode.inclusive,
        regime: TaxRegime.gstIndia,
      ).negated;
      expect(split.gross, -50000);
      expect(split.net + split.tax, split.gross);
      expect(split.cgst + split.sgst, split.tax);
    });

    test('a split and its negation cancel out exactly', () {
      final split = splitTax(
        amount: 33333,
        rateBps: 1800,
        mode: PriceMode.inclusive,
        regime: TaxRegime.gstIndia,
      );
      final nothing = split.plus(split.negated);
      expect(nothing.gross, 0);
      expect(nothing.net, 0);
      expect(nothing.tax, 0);
      expect(nothing.cgst, 0);
      expect(nothing.sgst, 0);
    });
  });

  group('TaxSummary', () {
    test('groups by rate and totals to the sum of the slabs', () {
      final summary = TaxSummary.of(<MapEntry<int, TaxedAmount>>[
        MapEntry<int, TaxedAmount>(
          500,
          splitTax(
            amount: 10000,
            rateBps: 500,
            mode: PriceMode.inclusive,
            regime: TaxRegime.gstIndia,
          ),
        ),
        MapEntry<int, TaxedAmount>(
          1200,
          splitTax(
            amount: 50000,
            rateBps: 1200,
            mode: PriceMode.inclusive,
            regime: TaxRegime.gstIndia,
          ),
        ),
        MapEntry<int, TaxedAmount>(
          500,
          splitTax(
            amount: 20000,
            rateBps: 500,
            mode: PriceMode.inclusive,
            regime: TaxRegime.gstIndia,
          ),
        ),
      ]);
      expect(summary.rates, <int>[500, 1200]);
      expect(summary.byRate[500]!.gross, 30000);
      expect(summary.byRate[1200]!.gross, 50000);
      expect(summary.total.gross, 80000);
      expect(summary.total.net + summary.total.tax, summary.total.gross);
    });

    test('an empty summary totals to nothing', () {
      const summary = TaxSummary(<int, TaxedAmount>{});
      expect(summary.isEmpty, isTrue);
      expect(summary.total.gross, 0);
    });
  });
}

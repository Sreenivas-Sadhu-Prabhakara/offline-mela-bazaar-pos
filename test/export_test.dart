import 'package:flutter_test/flutter_test.dart';
import 'package:mela_pos/domain/catalog.dart';
import 'package:mela_pos/domain/export.dart';
import 'package:mela_pos/domain/register.dart';
import 'package:mela_pos/domain/sale.dart';
import 'package:mela_pos/domain/tax.dart';

final DateTime _t0 = DateTime(2026, 2, 7, 11, 42);

const Product _vase = Product(
  id: 'p-vase',
  name: 'Blue pottery vase, "small"',
  unitPrice: 45000,
  // arithmetic fixture only: a real HSN 6912 sale has been 5% since 22 September 2025
  taxRateBps: 1200,
  hsn: '6912',
  openingStock: 6,
);

const Product _scarf = Product(
  id: 'p-scarf',
  name: 'Kalamkari scarf',
  unitPrice: 12000,
  taxRateBps: 500,
  hsn: '6214',
  openingStock: 20,
);

/// A fair with a sale, a refund and a cancellation in it.
Register _fair() {
  var register = const Register(
    stallName: 'Saraswati Crafts',
    stallCode: 'S1',
    regime: TaxRegime.gstIndia,
    priceMode: PriceMode.inclusive,
  ).withProduct(_vase).withProduct(_scarf);
  register = register.openDay(id: 'd1', label: 'Day 1', at: _t0)!;

  register = register
      .ringUp(
        id: 'e1',
        at: _t0,
        lines: <SaleLine>[register.cartLine(_vase, 3)],
        payments: const <Payment>[
          Payment(method: PayMethod.cash, amount: 135000),
        ],
      )
      .register!;
  register = register
      .ringUp(
        id: 'e2',
        at: _t0,
        lines: <SaleLine>[register.cartLine(_scarf, 2)],
        payments: const <Payment>[
          Payment(method: PayMethod.upi, amount: 24000),
        ],
      )
      .register!;
  register = register
      .refundSale(
        id: 'r1',
        at: _t0,
        saleId: 'e1',
        qtyByProduct: <String, int>{_vase.id: 1},
        payments: const <Payment>[
          Payment(method: PayMethod.cash, amount: 45000),
        ],
        note: 'chipped',
      )
      .register!;
  register = register
      .ringUp(
        id: 'e3',
        at: _t0,
        lines: <SaleLine>[register.cartLine(_scarf, 1)],
        payments: const <Payment>[
          Payment(method: PayMethod.cash, amount: 12000),
        ],
      )
      .register!;
  register = register
      .cancelSale(id: 'c1', at: _t0, saleId: 'e3', note: 'rung up twice')
      .register!;
  return register;
}

List<List<String>> _rows(String csv) {
  // Enough of a reader for the test's own data: the only quoted field here is
  // the product name with a comma and quotes in it.
  return <List<String>>[
    for (final line in csv.trim().split('\n')) _splitRow(line),
  ];
}

List<String> _splitRow(String line) {
  final fields = <String>[];
  final buffer = StringBuffer();
  var quoted = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (quoted) {
      if (ch == '"') {
        if (i + 1 < line.length && line[i + 1] == '"') {
          buffer.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        buffer.write(ch);
      }
    } else if (ch == '"') {
      quoted = true;
    } else if (ch == ',') {
      fields.add(buffer.toString());
      buffer.clear();
    } else {
      buffer.write(ch);
    }
  }
  fields.add(buffer.toString());
  return fields;
}

void main() {
  group('salesCsv', () {
    test('has a row per receipt line and one header', () {
      final rows = _rows(salesCsv(_fair()));
      expect(rows.first.first, 'receipt_no');
      // 3 sales lines + 1 refund line + 1 cancellation row.
      expect(rows.length, 6);
    });

    test('quotes a field with a comma or a quote in it', () {
      final csv = salesCsv(_fair());
      expect(csv, contains('"Blue pottery vase, ""small"""'));
      final rows = _rows(csv);
      final vaseRow = rows.firstWhere((r) => r[0] == 'S1-0001');
      expect(vaseRow[6], 'Blue pottery vase, "small"');
    });

    test('writes amounts as plain decimals a spreadsheet reads as numbers', () {
      final rows = _rows(salesCsv(_fair()));
      final header = rows.first;
      final sale = rows.firstWhere((r) => r[0] == 'S1-0001');
      expect(sale[header.indexOf('unit_price')], '450.00');
      expect(sale[header.indexOf('gross')], '1350.00');
      expect(sale[header.indexOf('qty')], '3');
      expect(sale[header.indexOf('tax_rate_percent')], '12');
      // 1350 inclusive of 12%: taxable 1205.36, tax 144.64.
      expect(sale[header.indexOf('taxable_value')], '1205.36');
      expect(sale[header.indexOf('tax')], '144.64');
      expect(sale[header.indexOf('cgst')], '72.32');
      expect(sale[header.indexOf('sgst')], '72.32');
      expect(sale[header.indexOf('igst')], '0.00');
    });

    test('a refund row is negative and names the receipt it reverses', () {
      final rows = _rows(salesCsv(_fair()));
      final header = rows.first;
      final refund = rows.firstWhere(
        (r) => r[header.indexOf('kind')] == 'refund',
      );
      expect(refund[header.indexOf('qty')], '-1');
      expect(refund[header.indexOf('gross')], '-450.00');
      expect(refund[header.indexOf('against_receipt_no')], 'S1-0001');
      expect(refund[header.indexOf('note')], 'chipped');
    });

    test('a cancelled receipt is marked, not dropped', () {
      final rows = _rows(salesCsv(_fair()));
      final header = rows.first;
      final cancelled = rows.firstWhere((r) => r[0] == 'S1-0004');
      expect(cancelled[header.indexOf('status')], 'cancelled');
      final note = rows.firstWhere(
        (r) => r[header.indexOf('kind')] == 'cancellation',
      );
      expect(note[header.indexOf('against_receipt_no')], 'S1-0004');
      expect(note[header.indexOf('product')], '');
    });

    test('an empty register exports a header and nothing else', () {
      expect(_rows(salesCsv(const Register())).length, 1);
    });
  });

  group('taxSummaryCsv', () {
    test('one row per rate plus a total that is the sum of them', () {
      final rows = _rows(taxSummaryCsv(_fair()));
      final header = rows.first;
      expect(header.first, 'tax_rate_percent');
      final five = rows.firstWhere((r) => r[0] == '5');
      final twelve = rows.firstWhere((r) => r[0] == '12');
      final total = rows.firstWhere((r) => r[0] == 'total');
      // 2 scarves at ₹120 (the third was cancelled), 2 vases after the refund.
      expect(five[header.indexOf('gross')], '240.00');
      expect(twelve[header.indexOf('gross')], '900.00');
      expect(total[header.indexOf('gross')], '1140.00');

      // Read back as minor units, so the check itself never touches a float.
      int minor(String decimal) => int.parse(decimal.replaceAll('.', ''));
      expect(
        minor(total[header.indexOf('taxable_value')]) +
            minor(total[header.indexOf('total_tax')]),
        minor(total[header.indexOf('gross')]),
      );
    });
  });

  group('stockCsv', () {
    test('reports brought, sold net of refunds, and what is left', () {
      final rows = _rows(stockCsv(_fair()));
      final header = rows.first;
      final vase = rows.firstWhere((r) => r[0].startsWith('Blue pottery'));
      expect(vase[header.indexOf('brought')], '6');
      expect(vase[header.indexOf('sold_net_of_refunds')], '2');
      expect(vase[header.indexOf('remaining')], '4');
      expect(vase[header.indexOf('takings')], '900.00');
      final scarf = rows.firstWhere((r) => r[0] == 'Kalamkari scarf');
      expect(scarf[header.indexOf('sold_net_of_refunds')], '2');
      expect(scarf[header.indexOf('remaining')], '18');
    });
  });

  group('formatFairSummary', () {
    test('names the stall, the takings and what sold', () {
      final text = formatFairSummary(_fair());
      expect(text, contains('Saraswati Crafts'));
      expect(text, contains('Takings: ₹1,140'));
      expect(text, contains('Blue pottery vase, "small": 2 pc'));
      expect(text, contains('GST: '));
    });

    test('an empty register still reads as a summary', () {
      final text = formatFairSummary(const Register());
      expect(text, contains('Stall'));
      expect(text, contains('Receipts in series: 0'));
    });
  });

  group('exportFileName', () {
    test('is a filename a stallholder recognises months later', () {
      expect(
        exportFileName(_fair(), 'sales', DateTime(2026, 2, 7)),
        'saraswati-crafts-sales-20260207.csv',
      );
    });

    test('falls back when the stall has no name yet', () {
      expect(
        exportFileName(const Register(), 'tax', DateTime(2026, 12, 1)),
        'stall-tax-20261201.csv',
      );
    });
  });
}

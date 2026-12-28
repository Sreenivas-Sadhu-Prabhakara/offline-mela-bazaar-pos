import 'package:flutter_test/flutter_test.dart';
import 'package:mela_pos/domain/catalog.dart';
import 'package:mela_pos/domain/receipt.dart';
import 'package:mela_pos/domain/register.dart';
import 'package:mela_pos/domain/sale.dart';
import 'package:mela_pos/domain/tax.dart';

final DateTime _t0 = DateTime(2026, 2, 7, 11, 42);

const Product _vase = Product(
  id: 'p-vase',
  name: 'Blue pottery vase',
  unitPrice: 45000,
  // arithmetic fixture only: a real HSN 6912 sale has been 5% since 22 September 2025
  taxRateBps: 1200,
  hsn: '6912',
  openingStock: 6,
);

Register _stall({
  TaxRegime regime = TaxRegime.gstIndia,
  PriceMode mode = PriceMode.inclusive,
  String taxId = '07ABCDE1234F1Z5',
  String footer = '',
}) {
  final register = Register(
    stallName: 'Saraswati Crafts',
    stallCode: 'S1',
    address: 'Stall 14, Dilli Haat',
    taxId: taxId,
    regime: regime,
    priceMode: mode,
    receiptFooter: footer,
  ).withProduct(_vase);
  return register.openDay(id: 'd1', label: 'Day 1', at: _t0)!;
}

({Register register, SaleEntry entry}) _sell(
  Register register, {
  int qty = 2,
  bool interState = false,
  String customerName = '',
  String customerTaxId = '',
}) {
  final line = register.cartLine(_vase, qty);
  final gross = line
      .taxed(register.priceMode, register.regime, interState: interState)
      .gross;
  final result = register.ringUp(
    id: 'e1',
    at: _t0,
    lines: <SaleLine>[line],
    payments: <Payment>[Payment(method: PayMethod.cash, amount: gross)],
    interState: interState,
    customerName: customerName,
    customerTaxId: customerTaxId,
  );
  expect(result.error, isNull);
  return (register: result.register!, entry: result.entry!);
}

void main() {
  group('an Indian tax invoice', () {
    test('carries the stall, the number, the lines and the GST split', () {
      final sold = _sell(_stall());
      final text = formatReceipt(sold.register, sold.entry);
      expect(text, contains('SARASWATI CRAFTS'));
      expect(text, contains('Stall 14, Dilli Haat'));
      expect(text, contains('GSTIN 07ABCDE1234F1Z5'));
      expect(text, contains('Tax invoice'));
      expect(text, contains('S1-0001'));
      expect(text, contains('2026-02-07 11:42'));
      expect(text, contains('Blue pottery vase'));
      expect(text, contains('6912'));
      expect(text, contains('2 pc x 450.00'));
      expect(text, contains('900.00'));
      expect(text, contains('CGST'));
      expect(text, contains('SGST'));
      expect(text, isNot(contains('IGST')));
      expect(text, contains('prices include tax'));
      expect(text, contains('Cash'));
    });

    test('an inter-state sale shows IGST and no CGST/SGST', () {
      final sold = _sell(_stall(), interState: true);
      final text = formatReceipt(sold.register, sold.entry);
      expect(text, contains('IGST'));
      expect(text, isNot(contains('CGST')));
    });

    test('tax-exclusive prices say so and add up to the total', () {
      final sold = _sell(_stall(mode: PriceMode.exclusive));
      final text = formatReceipt(sold.register, sold.entry);
      expect(text, contains('prices exclude tax'));
      // ₹900 net + 12% = ₹1,008.
      expect(sold.entry.grossAbs, 100800);
      expect(text, contains('1,008.00'));
    });

    test('the buyer goes on the receipt when they ask for it', () {
      final sold = _sell(
        _stall(),
        customerName: 'Hari Prasad',
        customerTaxId: '29AABCU9603R1ZM',
      );
      final text = formatReceipt(sold.register, sold.entry);
      expect(text, contains('Hari Prasad'));
      expect(text, contains('29AABCU9603R1ZM'));
    });
  });

  group('a Philippine receipt', () {
    test('is headed as an invoice (RA 11976) and shows one VAT figure', () {
      final sold = _sell(
        _stall(regime: TaxRegime.vatPhilippines, taxId: '123-456-789-000'),
      );
      final text = formatReceipt(sold.register, sold.entry);
      expect(text, contains('Invoice'));
      expect(text, isNot(contains('Official receipt')));
      expect(text, contains('TIN 123-456-789-000'));
      expect(text, contains('VAT'));
      expect(text, isNot(contains('CGST')));
    });
  });

  group('an unregistered stall', () {
    test('shows no tax at all and calls it a sales receipt', () {
      final sold = _sell(_stall(regime: TaxRegime.none, taxId: ''));
      final text = formatReceipt(sold.register, sold.entry);
      expect(text, contains('Sales receipt'));
      expect(text, isNot(contains('GSTIN')));
      expect(text, isNot(contains('Taxable value')));
      expect(text, contains('900.00'));
    });
  });

  group('corrections', () {
    test('a refund is headed as a credit note and names the receipt', () {
      final sold = _sell(_stall(), qty: 3);
      final refunded = sold.register.refundSale(
        id: 'r1',
        at: _t0,
        saleId: 'e1',
        qtyByProduct: <String, int>{_vase.id: 1},
        payments: const <Payment>[
          Payment(method: PayMethod.cash, amount: 45000),
        ],
        note: 'chipped rim',
      );
      final text = formatReceipt(refunded.register!, refunded.entry!);
      expect(text, contains('Refund / credit note'));
      expect(text, contains('S1-0002'));
      expect(text, contains('S1-0001'), reason: 'it names what it reverses');
      expect(text, contains('REFUND'));
      expect(text, contains('450.00'));
      expect(text, contains('chipped rim'));
    });

    test('a cancellation prints as a cancellation with its reason', () {
      final sold = _sell(_stall());
      final cancelled = sold.register.cancelSale(
        id: 'c1',
        at: _t0,
        saleId: 'e1',
        note: 'rung up twice',
      );
      final text = formatReceipt(cancelled.register!, cancelled.entry!);
      expect(text, contains('CANCELLED'));
      expect(text, contains('S1-0001'));
      expect(text, contains('rung up twice'));
      expect(text, isNot(contains('Blue pottery vase')));
    });
  });

  group('layout', () {
    test('nothing is wider than the paper roll', () {
      final sold = _sell(
        _stall(
          footer:
              'Thank you. Goods once sold are taken back within seven days '
              'with this receipt.',
        ),
        qty: 7,
      );
      final text = formatReceipt(sold.register, sold.entry);
      for (final line in text.split('\n')) {
        expect(
          line.length,
          lessThanOrEqualTo(narrowReceiptWidth),
          reason: 'line too wide: "$line"',
        );
      }
    });

    test('an 80 mm roll is just as tidy', () {
      final sold = _sell(_stall());
      final text = formatReceipt(sold.register, sold.entry, width: 42);
      for (final line in text.split('\n')) {
        expect(line.length, lessThanOrEqualTo(42));
      }
      expect(text, contains('Blue pottery vase'));
    });

    test('a long product name wraps rather than losing its price', () {
      const long = Product(
        id: 'p-long',
        name: 'Hand-block printed Bagru cotton bedspread, king size, indigo',
        unitPrice: 320000,
        taxRateBps: 500,
      );
      final register = _stall().withProduct(long);
      final line = register.cartLine(long, 1);
      final result = register.ringUp(
        id: 'e9',
        at: _t0,
        lines: <SaleLine>[line],
        payments: const <Payment>[
          Payment(method: PayMethod.cash, amount: 320000),
        ],
      );
      final text = formatReceipt(result.register!, result.entry!);
      expect(text, contains('3,200.00'));
      for (final row in text.split('\n')) {
        expect(row.length, lessThanOrEqualTo(narrowReceiptWidth));
      }
    });

    test('the footer is printed only when the stall entered one', () {
      final bare = _sell(_stall());
      expect(
        formatReceipt(bare.register, bare.entry),
        isNot(contains('Thank you')),
      );
      final withFooter = _sell(_stall(footer: 'Thank you'));
      expect(
        formatReceipt(withFooter.register, withFooter.entry),
        contains('Thank you'),
      );
    });
  });
}

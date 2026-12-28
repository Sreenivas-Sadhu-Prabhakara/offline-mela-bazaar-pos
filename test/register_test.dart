import 'package:flutter_test/flutter_test.dart';
import 'package:mela_pos/domain/catalog.dart';
import 'package:mela_pos/domain/money.dart';
import 'package:mela_pos/domain/register.dart';
import 'package:mela_pos/domain/sale.dart';
import 'package:mela_pos/domain/tax.dart';

final DateTime _t0 = DateTime(2026, 2, 7, 10);

const Product _vase = Product(
  id: 'p-vase',
  name: 'Blue pottery vase',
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

/// A stall with a catalogue and a day open, ready to sell.
Register _trading() {
  var register = const Register(
    stallName: 'Saraswati Crafts',
    stallCode: 'S1',
    regime: TaxRegime.gstIndia,
    priceMode: PriceMode.inclusive,
    currency: Currency.inr,
  ).withProduct(_vase).withProduct(_scarf);
  register = register.openDay(
    id: 'd1',
    label: 'Day 1',
    at: _t0,
    openingFloat: 50000,
  )!;
  return register;
}

/// Rings up `qty` of a product and returns the register plus the receipt.
({Register register, SaleEntry entry}) _sell(
  Register register, {
  required Product product,
  int qty = 1,
  PayMethod method = PayMethod.cash,
  String id = 'e1',
  bool interState = false,
}) {
  final line = register.cartLine(product, qty);
  final gross = line
      .taxed(register.priceMode, register.regime, interState: interState)
      .gross;
  final result = register.ringUp(
    id: id,
    at: _t0,
    lines: <SaleLine>[line],
    payments: <Payment>[Payment(method: method, amount: gross)],
    interState: interState,
  );
  expect(result.error, isNull, reason: 'the sale should have been accepted');
  return (register: result.register!, entry: result.entry!);
}

void main() {
  group('trading days', () {
    test('nothing can be sold before a day is opened', () {
      final register = const Register().withProduct(_vase);
      final result = register.ringUp(
        id: 'e1',
        at: _t0,
        lines: <SaleLine>[register.cartLine(_vase, 1)],
        payments: const <Payment>[
          Payment(method: PayMethod.cash, amount: 45000),
        ],
      );
      expect(result.ok, isFalse);
      expect(result.error, contains('Open the day'));
    });

    test('only one day can be open at a time', () {
      final register = _trading();
      expect(register.currentSession?.id, 'd1');
      expect(register.openDay(id: 'd2', label: 'Day 2', at: _t0), isNull);
    });

    test('closing then opening gives a second day', () {
      var register = _trading();
      register = register.closeDay(at: _t0.add(const Duration(hours: 8)))!;
      expect(register.currentSession, isNull);
      register = register.openDay(
        id: 'd2',
        label: 'Day 2',
        at: _t0.add(const Duration(days: 1)),
      )!;
      expect(register.currentSession?.label, 'Day 2');
      expect(register.sessions.length, 2);
    });

    test('a day with no label is numbered', () {
      final register = const Register().openDay(
        id: 'd1',
        label: '  ',
        at: _t0,
      )!;
      expect(register.sessions.single.label, 'Day 1');
    });

    test('an impossible float is refused outright', () {
      expect(
        const Register().openDay(
          id: 'd1',
          label: 'Day 1',
          at: _t0,
          openingFloat: -1,
        ),
        isNull,
      );
    });
  });

  group('ringing up', () {
    test('a sale lands in the journal with the next number', () {
      final register = _trading();
      expect(register.nextSeq, 1);
      final first = _sell(register, product: _vase);
      expect(first.entry.seq, 1);
      expect(first.register.receiptNumber(1), 'S1-0001');
      final second = _sell(first.register, product: _scarf, id: 'e2');
      expect(second.entry.seq, 2);
      expect(second.register.entries.length, 2);
    });

    test('the receipt freezes the price, so a later edit cannot change it', () {
      final sold = _sell(_trading(), product: _vase);
      final after = sold.register.withProduct(
        _vase.copyWith(unitPrice: 99900, name: 'Renamed'),
      );
      final entry = after.entryById('e1')!;
      expect(entry.lines.single.unitPrice, 45000);
      expect(entry.lines.single.name, 'Blue pottery vase');
      expect(entry.grossAbs, 45000);
    });

    test('the tenders must add up to the total, exactly', () {
      final register = _trading();
      final line = register.cartLine(_vase, 1);
      final short = register.ringUp(
        id: 'e1',
        at: _t0,
        lines: <SaleLine>[line],
        payments: const <Payment>[
          Payment(method: PayMethod.cash, amount: 40000),
        ],
      );
      expect(short.ok, isFalse);
      expect(short.error, contains('do not add up'));

      final over = register.ringUp(
        id: 'e1',
        at: _t0,
        lines: <SaleLine>[line],
        payments: const <Payment>[
          Payment(method: PayMethod.cash, amount: 50000),
        ],
      );
      expect(over.ok, isFalse);
    });

    test('a split tender is accepted when it balances', () {
      final register = _trading();
      final line = register.cartLine(_vase, 2);
      final result = register.ringUp(
        id: 'e1',
        at: _t0,
        lines: <SaleLine>[line],
        payments: const <Payment>[
          Payment(method: PayMethod.cash, amount: 40000),
          Payment(method: PayMethod.gcash, amount: 50000, reference: '7788'),
        ],
      );
      expect(result.ok, isTrue);
      expect(result.entry!.signedAmountFor(PayMethod.gcash), 50000);
      expect(result.entry!.signedAmountFor(PayMethod.cash), 40000);
    });

    test('an empty receipt is refused', () {
      final result = _trading().ringUp(
        id: 'e1',
        at: _t0,
        lines: const <SaleLine>[],
        payments: const <Payment>[],
      );
      expect(result.ok, isFalse);
      expect(result.error, contains('Nothing'));
    });

    test('the same product twice on one receipt is refused', () {
      final register = _trading();
      final result = register.ringUp(
        id: 'e1',
        at: _t0,
        lines: <SaleLine>[
          register.cartLine(_vase, 1),
          register.cartLine(_vase, 2),
        ],
        payments: const <Payment>[
          Payment(method: PayMethod.cash, amount: 135000),
        ],
      );
      expect(result.ok, isFalse);
      expect(result.error, contains('twice'));
    });

    test('an unsellable line is refused', () {
      final register = _trading();
      final result = register.ringUp(
        id: 'e1',
        at: _t0,
        lines: <SaleLine>[register.cartLine(_vase, 0)],
        payments: const <Payment>[Payment(method: PayMethod.cash, amount: 0)],
      );
      expect(result.ok, isFalse);
    });

    test('under no regime nothing is taxed, whatever the catalogue says', () {
      final register = _trading().copyWith(regime: TaxRegime.none);
      final sold = _sell(register, product: _vase, qty: 2);
      expect(sold.entry.lines.single.taxRateBps, 0);
      expect(sold.entry.taxed.tax, 0);
      expect(sold.entry.grossAbs, 90000);
    });
  });

  group('cancelling a receipt', () {
    test('leaves the receipt in the journal and stops it counting', () {
      final sold = _sell(_trading(), product: _vase, qty: 2);
      final result = sold.register.cancelSale(
        id: 'c1',
        at: _t0,
        saleId: 'e1',
        note: 'rung up twice',
      );
      expect(result.ok, isTrue);
      final after = result.register!;
      expect(after.entries.length, 2, reason: 'the sale is still there');
      expect(after.isCancelled('e1'), isTrue);
      expect(after.netSoldQty(_vase.id), 0);
      expect(after.taxSummary.total.gross, 0);
      expect(result.entry!.seq, 2, reason: 'a cancellation is a document too');
    });

    test('cannot be done twice', () {
      final sold = _sell(_trading(), product: _vase);
      final once = sold.register.cancelSale(id: 'c1', at: _t0, saleId: 'e1');
      final twice = once.register!.cancelSale(id: 'c2', at: _t0, saleId: 'e1');
      expect(twice.ok, isFalse);
      expect(twice.error, contains('Already cancelled'));
    });

    test('is refused once the day it belongs to is closed', () {
      final sold = _sell(_trading(), product: _vase);
      var register = sold.register.closeDay(at: _t0)!;
      register = register.openDay(id: 'd2', label: 'Day 2', at: _t0)!;
      final result = register.cancelSale(id: 'c1', at: _t0, saleId: 'e1');
      expect(result.ok, isFalse);
      expect(result.error, contains('closed'));
    });

    test('is refused once part of the receipt has been given back', () {
      final sold = _sell(_trading(), product: _vase, qty: 2);
      final refunded = sold.register.refundSale(
        id: 'r1',
        at: _t0,
        saleId: 'e1',
        qtyByProduct: <String, int>{_vase.id: 1},
        payments: const <Payment>[
          Payment(method: PayMethod.cash, amount: 45000),
        ],
      );
      final result = refunded.register!.cancelSale(
        id: 'c1',
        at: _t0,
        saleId: 'e1',
      );
      expect(result.ok, isFalse);
      expect(result.error, contains('refunded'));
    });

    test('a receipt that is not in the register cannot be cancelled', () {
      final result = _trading().cancelSale(id: 'c1', at: _t0, saleId: 'nope');
      expect(result.ok, isFalse);
    });
  });

  group('refunds', () {
    test('a partial refund is priced from the original receipt', () {
      final sold = _sell(_trading(), product: _vase, qty: 3);
      expect(sold.entry.grossAbs, 135000);
      final register = sold.register;
      expect(register.refundGross('e1', <String, int>{_vase.id: 1}), 45000);

      final result = register.refundSale(
        id: 'r1',
        at: _t0,
        saleId: 'e1',
        qtyByProduct: <String, int>{_vase.id: 1},
        payments: const <Payment>[
          Payment(method: PayMethod.cash, amount: 45000),
        ],
      );
      expect(result.ok, isTrue);
      final after = result.register!;
      expect(after.netSoldQty(_vase.id), 2);
      expect(after.outstandingGross('e1'), 90000);
      expect(after.refundableQty('e1', _vase.id), 2);
    });

    test('a refund is priced from the receipt, not from today\'s price', () {
      final sold = _sell(_trading(), product: _vase, qty: 1);
      final dearer = sold.register.withProduct(
        _vase.copyWith(unitPrice: 99900),
      );
      expect(dearer.refundGross('e1', <String, int>{_vase.id: 1}), 45000);
    });

    test('more than was sold cannot be given back', () {
      final sold = _sell(_trading(), product: _vase, qty: 2);
      final result = sold.register.refundSale(
        id: 'r1',
        at: _t0,
        saleId: 'e1',
        qtyByProduct: <String, int>{_vase.id: 3},
        payments: const <Payment>[
          Payment(method: PayMethod.cash, amount: 135000),
        ],
      );
      expect(result.ok, isFalse);
      expect(result.error, contains('Only 2'));
    });

    test('the same unit cannot be given back twice', () {
      final sold = _sell(_trading(), product: _vase, qty: 1);
      final once = sold.register.refundSale(
        id: 'r1',
        at: _t0,
        saleId: 'e1',
        qtyByProduct: <String, int>{_vase.id: 1},
        payments: const <Payment>[
          Payment(method: PayMethod.cash, amount: 45000),
        ],
      );
      final twice = once.register!.refundSale(
        id: 'r2',
        at: _t0,
        saleId: 'e1',
        qtyByProduct: <String, int>{_vase.id: 1},
        payments: const <Payment>[
          Payment(method: PayMethod.cash, amount: 45000),
        ],
      );
      expect(twice.ok, isFalse);
      expect(twice.error, contains('already been given back'));
    });

    test('a cancelled receipt cannot be refunded', () {
      final sold = _sell(_trading(), product: _vase);
      final cancelled = sold.register.cancelSale(
        id: 'c1',
        at: _t0,
        saleId: 'e1',
      );
      final result = cancelled.register!.refundSale(
        id: 'r1',
        at: _t0,
        saleId: 'e1',
        qtyByProduct: <String, int>{_vase.id: 1},
        payments: const <Payment>[
          Payment(method: PayMethod.cash, amount: 45000),
        ],
      );
      expect(result.ok, isFalse);
      expect(result.error, contains('cancelled'));
    });

    test('the money given back must add up to the refund', () {
      final sold = _sell(_trading(), product: _vase, qty: 2);
      final result = sold.register.refundSale(
        id: 'r1',
        at: _t0,
        saleId: 'e1',
        qtyByProduct: <String, int>{_vase.id: 1},
        payments: const <Payment>[
          Payment(method: PayMethod.cash, amount: 40000),
        ],
      );
      expect(result.ok, isFalse);
      expect(result.error, contains('does not add up'));
    });

    test('a refund after the close belongs to the day that is open now', () {
      final sold = _sell(_trading(), product: _vase, qty: 2);
      var register = sold.register.closeDay(at: _t0)!;
      register = register.openDay(id: 'd2', label: 'Day 2', at: _t0)!;
      final result = register.refundSale(
        id: 'r1',
        at: _t0,
        saleId: 'e1',
        qtyByProduct: <String, int>{_vase.id: 1},
        payments: const <Payment>[
          Payment(method: PayMethod.cash, amount: 45000),
        ],
      );
      expect(result.ok, isTrue);
      expect(result.entry!.sessionId, 'd2');
      // Day 1's takings are untouched by a refund paid out on day 2.
      final day1 = result.register!.tallyFor(
        result.register!.sessionById('d1')!,
      );
      expect(day1.takings, 90000);
    });

    test('a refund carries the original receipt\'s tax rules', () {
      final sold = _sell(_trading(), product: _vase, qty: 1, interState: true);
      // The stall changes its settings between the sale and the refund.
      final changed = sold.register.copyWith(
        regime: TaxRegime.none,
        priceMode: PriceMode.exclusive,
      );
      final result = changed.refundSale(
        id: 'r1',
        at: _t0,
        saleId: 'e1',
        qtyByProduct: <String, int>{_vase.id: 1},
        payments: const <Payment>[
          Payment(method: PayMethod.cash, amount: 45000),
        ],
      );
      expect(result.ok, isTrue);
      final refund = result.entry!;
      expect(refund.regime, TaxRegime.gstIndia);
      expect(refund.priceMode, PriceMode.inclusive);
      expect(refund.interState, isTrue);
      expect(refund.taxed.igst, -sold.entry.taxed.igst);
      expect(refund.grossAbs, 45000);
    });

    test('nothing chosen is refused', () {
      final sold = _sell(_trading(), product: _vase);
      final result = sold.register.refundSale(
        id: 'r1',
        at: _t0,
        saleId: 'e1',
        qtyByProduct: const <String, int>{},
        payments: const <Payment>[],
      );
      expect(result.ok, isFalse);
      expect(result.error, contains('Pick what'));
    });
  });

  group('stock', () {
    test('counts down from what was brought', () {
      var register = _trading();
      register = _sell(register, product: _vase, qty: 2).register;
      register = _sell(register, product: _scarf, qty: 5, id: 'e2').register;
      final lines = register.stockLines();
      final vase = lines.firstWhere((l) => l.product.id == _vase.id);
      expect(vase.sold, 2);
      expect(vase.remaining, 4);
      expect(vase.oversold, isFalse);
      final scarf = lines.firstWhere((l) => l.product.id == _scarf.id);
      expect(scarf.sold, 5);
      expect(scarf.remaining, 15);
    });

    test('shows an oversold line rather than clamping it to zero', () {
      var register = _trading();
      register = _sell(register, product: _vase, qty: 6).register;
      register = _sell(register, product: _vase, qty: 2, id: 'e2').register;
      final vase = register.stockLines().firstWhere(
        (l) => l.product.id == _vase.id,
      );
      expect(vase.sold, 8);
      expect(vase.remaining, -2);
      expect(vase.oversold, isTrue);
    });

    test('is sorted with the biggest seller first', () {
      var register = _trading();
      register = _sell(register, product: _scarf, qty: 7).register;
      register = _sell(register, product: _vase, qty: 2, id: 'e2').register;
      expect(register.stockLines().first.product.id, _scarf.id);
    });

    test('a sold product cannot be deleted from the catalogue', () {
      final sold = _sell(_trading(), product: _vase);
      final after = sold.register.withoutProduct(_vase.id);
      expect(after.productById(_vase.id), isNotNull);
      // One never sold can go.
      expect(after.withoutProduct(_scarf.id).productById(_scarf.id), isNull);
    });

    test('takings per product are net of refunds', () {
      final sold = _sell(_trading(), product: _vase, qty: 3);
      final refunded = sold.register.refundSale(
        id: 'r1',
        at: _t0,
        saleId: 'e1',
        qtyByProduct: <String, int>{_vase.id: 1},
        payments: const <Payment>[
          Payment(method: PayMethod.cash, amount: 45000),
        ],
      );
      expect(refunded.register!.netTakingsFor(_vase.id), 90000);
    });
  });

  group('the whole-fair tax summary', () {
    test('adds the slabs and ignores cancelled receipts', () {
      var register = _trading();
      register = _sell(register, product: _vase, qty: 2).register; // 12%
      register = _sell(
        register,
        product: _scarf,
        qty: 4,
        id: 'e2',
      ).register; // 5%
      final summary = register.taxSummary;
      expect(summary.rates, <int>[500, 1200]);
      expect(summary.total.gross, 90000 + 48000);
      expect(summary.total.net + summary.total.tax, summary.total.gross);

      final cancelled = register
          .cancelSale(id: 'c1', at: _t0, saleId: 'e1')
          .register!;
      expect(cancelled.taxSummary.total.gross, 48000);
    });
  });

  group('storage round-trip', () {
    test('a register survives being written and read back', () {
      var register = _trading();
      register = _sell(register, product: _vase, qty: 2).register;
      register = register
          .refundSale(
            id: 'r1',
            at: _t0,
            saleId: 'e1',
            qtyByProduct: <String, int>{_vase.id: 1},
            payments: const <Payment>[
              Payment(method: PayMethod.cash, amount: 45000),
            ],
          )
          .register!;
      register = register.closeDay(
        at: _t0,
        counted: <PayMethod, int>{PayMethod.cash: 50000},
        note: 'all good',
      )!;

      final copy = Register.fromJson(register.toJson());
      expect(copy.stallName, 'Saraswati Crafts');
      expect(copy.regime, TaxRegime.gstIndia);
      expect(copy.entries.length, register.entries.length);
      expect(copy.products.length, 2);
      expect(copy.netSoldQty(_vase.id), 1);
      expect(copy.sessions.single.counted[PayMethod.cash], 50000);
      expect(copy.sessions.single.note, 'all good');
      expect(copy.sessions.single.isOpen, isFalse);
      expect(copy.taxSummary.total.gross, register.taxSummary.total.gross);
    });

    test('junk comes back as an empty register rather than a crash', () {
      expect(Register.fromJson('not a register').entries, isEmpty);
      expect(Register.fromJson(null).products, isEmpty);
      expect(
        Register.fromJson(<String, Object?>{'entries': 'nope'}).entries,
        isEmpty,
      );
    });

    test('a document with the wrong type in every field still opens', () {
      // A hand-edited backup, or a file from a future version. The till must
      // open on a fair's first morning, not throw.
      final register = Register.fromJson(<String, Object?>{
        'stallName': 42,
        'stallCode': <String>[],
        'currency': 7,
        'regime': true,
        'priceMode': 1,
        'defaultTaxRateBps': 'twelve',
        'products': <Object?>[
          'not a product',
          <String, Object?>{'id': 1, 'name': null, 'unitPrice': '450'},
        ],
        'entries': <Object?>[
          <String, Object?>{
            'id': 'e1',
            'seq': '1',
            'kind': 99,
            'at': 'not a date',
            'lines': 'nope',
            'payments': <Object?>[42],
          },
        ],
        'sessions': <Object?>[
          <String, Object?>{'id': 'd1', 'counted': 'nope', 'closedAt': 5},
        ],
      });
      expect(register.stallName, '');
      expect(register.stallCode, 'S1');
      expect(register.currency, Currency.inr);
      expect(register.regime, TaxRegime.none);
      expect(register.defaultTaxRateBps, 0);
      expect(register.products.length, 1, reason: 'the readable one survives');
      expect(register.products.single.unitPrice, 0);
      expect(register.entries.single.kind, EntryKind.sale);
      expect(register.entries.single.lines, isEmpty);
      expect(register.entries.single.payments, isEmpty);
      expect(register.sessions.single.counted, isEmpty);
      expect(register.sessions.single.isOpen, isTrue);
      // And it can still be asked every question the UI asks.
      expect(register.taxSummary.total.gross, 0);
      expect(register.stockLines().length, 1);
      expect(register.tallyFor(register.sessions.single).takings, 0);
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:mela_pos/domain/cart.dart';
import 'package:mela_pos/domain/catalog.dart';
import 'package:mela_pos/domain/money.dart';
import 'package:mela_pos/domain/register.dart';
import 'package:mela_pos/domain/sale.dart';
import 'package:mela_pos/domain/tally.dart';
import 'package:mela_pos/domain/tax.dart';

final DateTime _t0 = DateTime(2026, 2, 7, 10);

const Product _pot = Product(
  id: 'p-pot',
  name: 'Terracotta pot',
  unitPrice: 30000, // ₹300
  taxRateBps: 1200,
  openingStock: 40,
);

Register _trading({int float = 50000}) {
  final register = const Register(
    stallName: 'Saraswati Crafts',
    regime: TaxRegime.gstIndia,
    priceMode: PriceMode.inclusive,
  ).withProduct(_pot);
  return register.openDay(
    id: 'd1',
    label: 'Day 1',
    at: _t0,
    openingFloat: float,
  )!;
}

Register _sell(
  Register register, {
  required String id,
  int qty = 1,
  PayMethod method = PayMethod.cash,
}) {
  final line = register.cartLine(_pot, qty);
  final result = register.ringUp(
    id: id,
    at: _t0,
    lines: <SaleLine>[line],
    payments: <Payment>[Payment(method: method, amount: line.amount)],
  );
  expect(result.error, isNull);
  return result.register!;
}

MethodTally _line(DayTally tally, PayMethod method) =>
    tally.methods.firstWhere((l) => l.method == method);

void main() {
  group('what the till expects', () {
    test('cash expected is the float plus the cash taken', () {
      var register = _trading();
      register = _sell(register, id: 'e1', qty: 2); // ₹600 cash
      register = _sell(register, id: 'e2', qty: 1); // ₹300 cash
      final tally = register.tallyFor(register.currentSession!);
      expect(_line(tally, PayMethod.cash).expected, 50000 + 90000);
      expect(tally.expectedCash, 140000);
      expect(tally.takings, 90000, reason: 'the float is not a taking');
      expect(tally.saleCount, 2);
      expect(tally.itemsSold, 3);
    });

    test('digital methods get their own line and no float', () {
      var register = _trading();
      register = _sell(register, id: 'e1', qty: 1, method: PayMethod.upi);
      register = _sell(register, id: 'e2', qty: 2, method: PayMethod.gcash);
      final tally = register.tallyFor(register.currentSession!);
      expect(_line(tally, PayMethod.upi).expected, 30000);
      expect(_line(tally, PayMethod.gcash).expected, 60000);
      expect(tally.digitalTakings, 90000);
      expect(tally.takings, 90000);
    });

    test('a split tender lands in both method lines', () {
      final register = _trading(float: 0);
      final line = register.cartLine(_pot, 3); // ₹900
      final result = register.ringUp(
        id: 'e1',
        at: _t0,
        lines: <SaleLine>[line],
        payments: const <Payment>[
          Payment(method: PayMethod.cash, amount: 40000),
          Payment(method: PayMethod.upi, amount: 50000),
        ],
      );
      final tally = result.register!.tallyFor(result.register!.currentSession!);
      expect(_line(tally, PayMethod.cash).expected, 40000);
      expect(_line(tally, PayMethod.upi).expected, 50000);
      expect(tally.takings, 90000);
    });

    test('a method nobody used and nobody counted is left off', () {
      final register = _sell(_trading(float: 0), id: 'e1');
      final tally = register.tallyFor(register.currentSession!);
      expect(tally.methods.length, 1);
      expect(tally.methods.single.method, PayMethod.cash);
    });

    test('the cash line still appears when only a float was put in', () {
      final register = _trading();
      final tally = register.tallyFor(register.currentSession!);
      expect(_line(tally, PayMethod.cash).expected, 50000);
      expect(tally.takings, 0);
    });
  });

  group('refunds and cancellations in the tally', () {
    test('a refund comes off the method it was paid back by', () {
      var register = _sell(_trading(), id: 'e1', qty: 3); // ₹900 cash
      register = register
          .refundSale(
            id: 'r1',
            at: _t0,
            saleId: 'e1',
            qtyByProduct: <String, int>{_pot.id: 1},
            payments: const <Payment>[
              Payment(method: PayMethod.cash, amount: 30000),
            ],
          )
          .register!;
      final tally = register.tallyFor(register.currentSession!);
      expect(_line(tally, PayMethod.cash).expected, 50000 + 60000);
      expect(tally.takings, 60000);
      expect(tally.refundCount, 1);
      expect(tally.itemsSold, 2);
    });

    test('a refund paid back by UPI does not touch the cash box', () {
      var register = _sell(_trading(), id: 'e1', qty: 3);
      register = register
          .refundSale(
            id: 'r1',
            at: _t0,
            saleId: 'e1',
            qtyByProduct: <String, int>{_pot.id: 1},
            payments: const <Payment>[
              Payment(method: PayMethod.upi, amount: 30000),
            ],
          )
          .register!;
      final tally = register.tallyFor(register.currentSession!);
      expect(_line(tally, PayMethod.cash).expected, 50000 + 90000);
      expect(_line(tally, PayMethod.upi).expected, -30000);
      expect(tally.takings, 60000);
    });

    test('a cancelled receipt contributes nothing at all', () {
      var register = _sell(_trading(), id: 'e1', qty: 2);
      register = _sell(register, id: 'e2', qty: 1);
      register = register.cancelSale(id: 'c1', at: _t0, saleId: 'e1').register!;
      final tally = register.tallyFor(register.currentSession!);
      expect(tally.takings, 30000);
      expect(tally.saleCount, 1);
      expect(tally.itemsSold, 1);
      expect(tally.cancellationCount, 1);
      expect(_line(tally, PayMethod.cash).expected, 50000 + 30000);
    });
  });

  group('counting against the register', () {
    test('an exact count reconciles', () {
      var register = _sell(_trading(), id: 'e1', qty: 2);
      register = register.closeDay(
        at: _t0,
        counted: <PayMethod, int>{PayMethod.cash: 110000},
      )!;
      final tally = register.tallyFor(register.sessions.single);
      expect(tally.reconciles, isTrue);
      expect(tally.netVariance, 0);
      expect(tally.discrepancies, isEmpty);
      expect(_line(tally, PayMethod.cash).variance, 0);
    });

    test('a short box is reported as short, to the paise', () {
      var register = _sell(_trading(), id: 'e1', qty: 2);
      register = register.closeDay(
        at: _t0,
        counted: <PayMethod, int>{PayMethod.cash: 109999},
      )!;
      final tally = register.tallyFor(register.sessions.single);
      expect(tally.reconciles, isFalse);
      expect(tally.netVariance, -1);
      expect(tally.discrepancies.single.method, PayMethod.cash);
    });

    test('an unexplained surplus is a discrepancy too', () {
      var register = _sell(_trading(), id: 'e1', qty: 2);
      register = register.closeDay(
        at: _t0,
        counted: <PayMethod, int>{PayMethod.cash: 120000},
      )!;
      final tally = register.tallyFor(register.sessions.single);
      expect(tally.netVariance, 10000);
      expect(tally.reconciles, isFalse);
    });

    test('not counted is not the same as counting zero', () {
      var register = _sell(_trading(), id: 'e1', method: PayMethod.upi);
      register = register.closeDay(
        at: _t0,
        counted: <PayMethod, int>{PayMethod.cash: 50000},
      )!;
      final tally = register.tallyFor(register.sessions.single);
      expect(_line(tally, PayMethod.upi).counted, isNull);
      expect(_line(tally, PayMethod.upi).variance, isNull);
      expect(
        tally.reconciles,
        isTrue,
        reason: 'an uncounted method cannot disagree with anything',
      );
      expect(tally.netVariance, 0);
    });

    test('variances across methods are reported one by one, and netted', () {
      var register = _sell(_trading(), id: 'e1', qty: 1);
      register = _sell(register, id: 'e2', qty: 1, method: PayMethod.gcash);
      register = register.closeDay(
        at: _t0,
        counted: <PayMethod, int>{
          PayMethod.cash: 75000, // ₹50 short of 80000
          PayMethod.gcash: 35000, // ₹50 over 30000
        },
      )!;
      final tally = register.tallyFor(register.sessions.single);
      expect(tally.discrepancies.length, 2);
      expect(_line(tally, PayMethod.cash).variance, -5000);
      expect(_line(tally, PayMethod.gcash).variance, 5000);
      expect(tally.netVariance, 0, reason: 'they cancel, but both are flagged');
      expect(tally.reconciles, isFalse);
    });

    test('a negative count is refused rather than stored', () {
      final register = _sell(_trading(), id: 'e1');
      expect(
        register.closeDay(
          at: _t0,
          counted: <PayMethod, int>{PayMethod.cash: -1},
        ),
        isNull,
      );
    });

    test('closing with nothing open is refused', () {
      final register = const Register().closeDay(at: _t0);
      expect(register, isNull);
    });
  });

  group('a closed day stays settled', () {
    test('a later day cannot change a closed day\'s figures', () {
      var register = _sell(_trading(), id: 'e1', qty: 2);
      register = register.closeDay(
        at: _t0,
        counted: <PayMethod, int>{PayMethod.cash: 110000},
      )!;
      final atClose = register.tallyFor(register.sessions.single).takings;

      register = register.openDay(id: 'd2', label: 'Day 2', at: _t0)!;
      register = _sell(register, id: 'e2', qty: 5);
      register = register
          .refundSale(
            id: 'r1',
            at: _t0,
            saleId: 'e1',
            qtyByProduct: <String, int>{_pot.id: 1},
            payments: const <Payment>[
              Payment(method: PayMethod.cash, amount: 30000),
            ],
          )
          .register!;

      final day1 = register.tallyFor(register.sessionById('d1')!);
      expect(day1.takings, atClose);
      expect(day1.reconciles, isTrue);
      final day2 = register.tallyFor(register.sessionById('d2')!);
      expect(day2.takings, 150000 - 30000);
    });

    test(
      'entries from other days are ignored, so callers cannot misfilter',
      () {
        var register = _sell(_trading(), id: 'e1', qty: 2);
        register = register.closeDay(at: _t0)!;
        register = register.openDay(id: 'd2', label: 'Day 2', at: _t0)!;
        register = _sell(register, id: 'e2', qty: 1);
        final day2 = buildDayTally(
          session: register.sessionById('d2')!,
          entries: register.entries, // the whole journal
          cancelledEntryIds: register.cancelledEntryIds,
        );
        expect(day2.saleCount, 1);
        expect(day2.takings, 30000);
      },
    );
  });

  group('the worked example on the explainer page', () {
    // docs/index.html prints these figures. If this test fails, the page is
    // wrong and must be corrected with it.
    const vase = Product(
      id: 'p-vase',
      name: 'Blue pottery vase',
      unitPrice: 45000,
      taxRateBps: 500, // listed handicraft, 5% since 22 September 2025
      hsn: '6912',
      openingStock: 6,
    );
    const scarf = Product(
      id: 'p-scarf',
      name: 'Kalamkari scarf',
      unitPrice: 12000,
      taxRateBps: 500,
    );

    test('two vases, two scarves, one refund, then the close', () {
      var register = const Register(
        stallName: 'Saraswati Crafts',
        stallCode: 'S1',
        regime: TaxRegime.gstIndia,
        priceMode: PriceMode.inclusive,
      ).withProduct(vase).withProduct(scarf);
      register = register.openDay(
        id: 'd1',
        label: 'Day 1',
        at: _t0,
        openingFloat: 50000,
      )!;

      // S1-0001 — two vases at ₹450, cash.
      final sale = register.ringUp(
        id: 'e1',
        at: _t0,
        lines: <SaleLine>[register.cartLine(vase, 2)],
        payments: const <Payment>[
          Payment(method: PayMethod.cash, amount: 90000),
        ],
      );
      register = sale.register!;
      expect(register.receiptNumber(sale.entry!.seq), 'S1-0001');
      final taxed = sale.entry!.taxed;
      expect(taxed.gross, 90000);
      expect(taxed.net, 85714, reason: 'taxable ₹857.14');
      expect(taxed.tax, 4286, reason: 'GST ₹42.86');
      expect(taxed.cgst, 2143, reason: 'CGST ₹21.43');
      expect(taxed.sgst, 2143, reason: 'SGST ₹21.43');
      expect(taxed.cgst + taxed.sgst, taxed.tax);

      // ₹1,000 handed over for a ₹900 bill.
      expect(changeDue(gross: 90000, cashGiven: 100000), 10000);

      // S1-0002 — two scarves at ₹120, by UPI.
      register = register
          .ringUp(
            id: 'e2',
            at: _t0,
            lines: <SaleLine>[register.cartLine(scarf, 2)],
            payments: const <Payment>[
              Payment(method: PayMethod.upi, amount: 24000, reference: '4321'),
            ],
          )
          .register!;

      // S1-0003 — one vase back, chipped, priced from S1-0001.
      final refund = register.refundSale(
        id: 'r1',
        at: _t0,
        saleId: 'e1',
        qtyByProduct: <String, int>{vase.id: 1},
        payments: const <Payment>[
          Payment(method: PayMethod.cash, amount: 45000),
        ],
        note: 'chipped',
      );
      register = refund.register!;
      expect(register.receiptNumber(refund.entry!.seq), 'S1-0003');
      expect(refund.entry!.grossAbs, 45000);
      expect(register.refundableQty('e1', vase.id), 1);
      expect(register.netSoldQty(vase.id), 1);

      // The close: ₹500 float + ₹900 − ₹450 = ₹950 in the box, ₹240 by UPI.
      register = register.closeDay(
        at: _t0,
        counted: <PayMethod, int>{PayMethod.cash: 90000},
      )!;
      final tally = register.tallyFor(register.sessions.single);
      expect(_line(tally, PayMethod.cash).expected, 95000);
      expect(_line(tally, PayMethod.upi).expected, 24000);
      expect(_line(tally, PayMethod.cash).variance, -5000, reason: 'short ₹50');
      expect(_line(tally, PayMethod.upi).variance, isNull);
      expect(tally.reconciles, isFalse);
    });
  });

  group('countOf', () {
    test('says receipt once and receipts otherwise', () {
      expect(countOf(0, 'receipt'), '0 receipts');
      expect(countOf(1, 'receipt'), '1 receipt');
      expect(countOf(2, 'receipt'), '2 receipts');
      expect(countOf(1, 'day', 'days'), '1 day');
      expect(countOf(3, 'day', 'days'), '3 days');
    });
  });

  group('formatTally', () {
    test('names the day, the takings and the variance in words', () {
      var register = _sell(_trading(), id: 'e1', qty: 2);
      register = register.closeDay(
        at: _t0,
        counted: <PayMethod, int>{PayMethod.cash: 105000},
        note: 'gave wrong change',
      )!;
      final text = formatTally(
        register.tallyFor(register.sessions.single),
        Currency.inr,
        stallName: 'Saraswati Crafts',
      );
      expect(text, contains('Saraswati Crafts'));
      expect(text, contains('Day 1'));
      expect(text, contains('Takings: ₹600'));
      expect(text, contains('expected ₹1,100'));
      expect(text, contains('counted  ₹1,050'));
      expect(text, contains('short ₹50'));
      expect(text, contains('gave wrong change'));
    });

    test('says plainly when a method was never counted', () {
      final register = _sell(_trading(float: 0), id: 'e1');
      final text = formatTally(
        register.tallyFor(register.currentSession!),
        Currency.inr,
      );
      expect(text, contains('Still trading'));
      expect(text, contains('not counted'));
    });
  });
}

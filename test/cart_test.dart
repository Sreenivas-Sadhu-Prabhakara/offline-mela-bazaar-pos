import 'package:flutter_test/flutter_test.dart';
import 'package:mela_pos/domain/cart.dart';
import 'package:mela_pos/domain/money.dart';
import 'package:mela_pos/domain/sale.dart';
import 'package:mela_pos/domain/tax.dart';

SaleLine _line(String id, {int price = 50000, int rate = 1200, int qty = 1}) =>
    SaleLine(
      productId: id,
      name: 'Item $id',
      qty: qty,
      unitPrice: price,
      taxRateBps: rate,
    );

void main() {
  group('Cart', () {
    test('tapping the same item twice raises its quantity, not its lines', () {
      var cart = Cart.empty;
      cart = cart.change(_line('a'), 1);
      cart = cart.change(_line('a'), 1);
      cart = cart.change(_line('a'), 1);
      expect(cart.lines.length, 1);
      expect(cart.qtyOf('a'), 3);
      expect(cart.itemCount, 3);
    });

    test('a line driven to zero leaves the counter', () {
      var cart = Cart.empty.change(_line('a'), 2);
      cart = cart.change(_line('a'), -2);
      expect(cart.isEmpty, isTrue);
      expect(cart.qtyOf('a'), 0);
    });

    test('a line cannot go negative', () {
      final cart = Cart.empty.change(_line('a'), 1).change(_line('a'), -5);
      expect(cart.isEmpty, isTrue);
    });

    test('refuses to go past the per-line cap', () {
      final cart = Cart.empty.change(_line('a'), maxQty);
      expect(cart.qtyOf('a'), maxQty);
      expect(cart.change(_line('a'), 1).qtyOf('a'), maxQty);
    });

    test('the total is the sum of the lines, and adds up', () {
      final cart = Cart.empty
          .change(_line('a', price: 50000), 2)
          .change(_line('b', price: 12500), 1);
      final total = cart.totalFor(PriceMode.inclusive, TaxRegime.gstIndia);
      expect(total.gross, 112500);
      expect(total.net + total.tax, total.gross);
      expect(total.cgst + total.sgst, total.tax);
    });

    test('groups the tax by rate for the receipt', () {
      final cart = Cart.empty
          .change(_line('a', price: 50000, rate: 1200), 1)
          .change(_line('b', price: 10000, rate: 500), 1);
      final summary = cart.summaryFor(PriceMode.inclusive, TaxRegime.gstIndia);
      expect(summary.rates, <int>[500, 1200]);
      expect(summary.total.gross, 60000);
    });

    test('an empty cart is worth nothing', () {
      final total = Cart.empty.totalFor(
        PriceMode.inclusive,
        TaxRegime.gstIndia,
      );
      expect(total.gross, 0);
      expect(total.tax, 0);
    });
  });

  group('Tender', () {
    test('one method covering the whole bill balances', () {
      final tender = Tender.single(PayMethod.cash, 112500);
      expect(tender.total, 112500);
      expect(tender.covers(112500), isTrue);
      expect(tender.shortBy(112500), 0);
    });

    test('a split across two methods balances only when it adds up', () {
      var tender = Tender.empty.withMethod(PayMethod.cash, 50000);
      expect(tender.shortBy(112500), 62500);
      tender = tender.withMethod(PayMethod.upi, 62500, reference: '4321');
      expect(tender.covers(112500), isTrue);
      final payments = tender.toPayments();
      expect(payments.length, 2);
      expect(
        payments.firstWhere((p) => p.method == PayMethod.upi).reference,
        '4321',
      );
    });

    test('overpaying is reported as a negative shortfall, never accepted', () {
      final tender = Tender.single(PayMethod.gcash, 120000);
      expect(tender.shortBy(112500), -7500);
      expect(tender.covers(112500), isFalse);
    });

    test('setting a method to zero removes it and its reference', () {
      final tender = Tender.empty
          .withMethod(PayMethod.upi, 5000, reference: '9999')
          .withMethod(PayMethod.upi, 0);
      expect(tender.amounts.containsKey(PayMethod.upi), isFalse);
      expect(tender.references.containsKey(PayMethod.upi), isFalse);
      expect(tender.toPayments(), isEmpty);
    });
  });

  group('changeDue', () {
    test('is what is left of the note after the bill', () {
      expect(changeDue(gross: 47500, cashGiven: 50000), 2500);
    });

    test('is nothing when the money is exact or short', () {
      expect(changeDue(gross: 50000, cashGiven: 50000), 0);
      expect(changeDue(gross: 50000, cashGiven: 20000), 0);
    });

    test('only counts the part of the bill being paid in cash', () {
      // ₹1,000 bill: ₹600 by UPI, a ₹500 note for the rest.
      expect(
        changeDue(gross: 100000, cashGiven: 50000, otherTenders: 60000),
        10000,
      );
    });

    test('is nothing when the bill was settled without cash', () {
      expect(changeDue(gross: 100000, cashGiven: 0, otherTenders: 100000), 0);
    });
  });
}

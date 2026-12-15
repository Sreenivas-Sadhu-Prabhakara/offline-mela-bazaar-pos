/// The sale being rung up right now, before it reaches the journal.
///
/// The cart is the only mutable-feeling thing in the app, and it is still
/// immutable: every tap returns a new cart. Nothing here touches the register,
/// so a half-finished sale can be abandoned without leaving a trace.
///
/// Pure Dart.
library;

import 'money.dart';
import 'sale.dart';
import 'tax.dart';

/// Goods on the counter.
///
/// At most one line per product: tapping the same item twice raises its
/// quantity rather than adding a second line, which keeps a receipt's lines
/// one-to-one with its products and makes a later partial refund exact.
class Cart {
  const Cart(this.lines);

  static const Cart empty = Cart(<SaleLine>[]);

  final List<SaleLine> lines;

  bool get isEmpty => lines.isEmpty;

  bool get isNotEmpty => lines.isNotEmpty;

  /// Units on the counter, across every line.
  int get itemCount {
    var total = 0;
    for (final line in lines) {
      total += line.qty;
    }
    return total;
  }

  int qtyOf(String productId) {
    for (final line in lines) {
      if (line.productId == productId) return line.qty;
    }
    return 0;
  }

  /// Adds [delta] units of a line, or starts it at [delta] if it is not on
  /// the counter yet. A line driven to zero or below leaves the cart.
  ///
  /// [template] carries the frozen price and rate — build it with
  /// `Register.cartLine` so it always matches the catalogue right now.
  Cart change(SaleLine template, int delta) {
    final current = qtyOf(template.productId);
    final wanted = current + delta;
    if (wanted <= 0) return withoutProduct(template.productId);
    if (wanted > maxQty) return this;
    final next = <SaleLine>[];
    var replaced = false;
    for (final line in lines) {
      if (line.productId == template.productId) {
        next.add(template.copyWith(qty: wanted));
        replaced = true;
      } else {
        next.add(line);
      }
    }
    if (!replaced) next.add(template.copyWith(qty: wanted));
    return Cart(next);
  }

  Cart withoutProduct(String productId) => Cart(<SaleLine>[
    for (final line in lines)
      if (line.productId != productId) line,
  ]);

  /// What the counter comes to, split for the receipt.
  TaxedAmount totalFor(
    PriceMode mode,
    TaxRegime regime, {
    bool interState = false,
  }) {
    var total = TaxedAmount.zero;
    for (final line in lines) {
      total = total.plus(line.taxed(mode, regime, interState: interState));
    }
    return total;
  }

  /// Tax by rate, for the slab table on the receipt.
  TaxSummary summaryFor(
    PriceMode mode,
    TaxRegime regime, {
    bool interState = false,
  }) => TaxSummary.of(<MapEntry<int, TaxedAmount>>[
    for (final line in lines)
      MapEntry<int, TaxedAmount>(
        line.taxRateBps,
        line.taxed(mode, regime, interState: interState),
      ),
  ]);
}

/// How the customer is paying, while it is still being entered.
///
/// A tender is only a receipt once it adds up to the total; until then
/// [shortBy] says how much is still owed and the till will not let the sale
/// through.
class Tender {
  const Tender(this.amounts, [this.references = const <PayMethod, String>{}]);

  static const Tender empty = Tender(<PayMethod, int>{});

  /// Minor units taken by each method. A method not in the map was not used.
  final Map<PayMethod, int> amounts;

  /// The reference digits typed for a UPI or GCash payment, if any.
  final Map<PayMethod, String> references;

  /// The whole tender in one method — the overwhelmingly common case.
  factory Tender.single(
    PayMethod method,
    int amount, {
    String reference = '',
  }) => Tender(
    <PayMethod, int>{method: amount},
    <PayMethod, String>{if (reference.isNotEmpty) method: reference},
  );

  int get total {
    var sum = 0;
    for (final amount in amounts.values) {
      sum += amount;
    }
    return sum;
  }

  Tender withMethod(PayMethod method, int amount, {String? reference}) {
    final nextAmounts = Map<PayMethod, int>.from(amounts);
    final nextRefs = Map<PayMethod, String>.from(references);
    if (amount <= 0) {
      nextAmounts.remove(method);
      nextRefs.remove(method);
    } else {
      nextAmounts[method] = amount;
      if (reference != null) {
        if (reference.trim().isEmpty) {
          nextRefs.remove(method);
        } else {
          nextRefs[method] = reference.trim();
        }
      }
    }
    return Tender(nextAmounts, nextRefs);
  }

  /// How much of [gross] is still unpaid. Negative when too much has been
  /// entered, which is a mistake rather than a tip — see [changeDue] for cash
  /// handed over.
  int shortBy(int gross) => gross - total;

  bool covers(int gross) => total == gross;

  List<Payment> toPayments() => <Payment>[
    for (final method in PayMethod.values)
      if ((amounts[method] ?? 0) > 0)
        Payment(
          method: method,
          amount: amounts[method]!,
          reference: references[method] ?? '',
        ),
  ];
}

/// Change to hand back when the customer gives [cashGiven] against a bill of
/// [gross], with [otherTenders] already settled by UPI, GCash or card.
///
/// Zero when they gave the exact amount or less — the till never invents
/// change it was not given the notes for.
int changeDue({
  required int gross,
  required int cashGiven,
  int otherTenders = 0,
}) {
  final owedInCash = gross - otherTenders;
  final change = cashGiven - owedInCash;
  return change > 0 ? change : 0;
}

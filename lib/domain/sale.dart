/// The sales journal: receipts, refunds and voids.
///
/// The journal is **append-only**. A receipt is never edited and never
/// deleted. A mistake is corrected by appending another numbered entry — a
/// void that cancels the whole receipt, or a refund that gives part of it
/// back — so the paper the customer is holding can always be matched to a
/// line in the register.
///
/// Everything a receipt's money depends on is frozen onto the entry when it is
/// rung up: the name, the HSN code, the unit price, the tax rate, the regime
/// and the place of supply. Changing a product's price next week cannot change
/// what last week's receipt said.
///
/// Pure Dart.
library;

import 'money.dart';
import 'stored.dart';
import 'tax.dart';

/// How the customer paid.
///
/// The three the catalogue entry names, plus one bucket for a card, a cheque
/// or a bank transfer, which a bigger craft order sometimes arrives as.
enum PayMethod {
  cash('Cash', true),
  upi('UPI', false),
  gcash('GCash', false),
  other('Card / transfer', false);

  const PayMethod(this.label, this.isCash);

  /// What it is called on screen and on the receipt.
  final String label;

  /// Whether this money ends up in the cash box, and so in the cash tally.
  final bool isCash;

  static PayMethod fromName(String? name) {
    for (final m in PayMethod.values) {
      if (m.name == name) return m;
    }
    return PayMethod.cash;
  }
}

/// What an entry in the journal is.
enum EntryKind {
  /// Goods sold.
  sale,

  /// Part or all of a sale given back, with its own numbered credit note.
  refund,

  /// A whole receipt cancelled — rung up wrong, customer walked away. The
  /// cancelled receipt stays in the journal; this entry says it does not
  /// count.
  cancellation;

  static EntryKind fromName(String? name) {
    for (final k in EntryKind.values) {
      if (k.name == name) return k;
    }
    return EntryKind.sale;
  }
}

/// One line of a receipt, with everything it needs frozen onto it.
class SaleLine {
  const SaleLine({
    required this.productId,
    required this.name,
    required this.qty,
    required this.unitPrice,
    this.taxRateBps = 0,
    this.hsn = '',
    this.unitLabel = 'pc',
  });

  factory SaleLine.fromJson(Map<String, Object?> json) => SaleLine(
    productId: readString(json['productId']),
    name: readString(json['name']),
    qty: readInt(json['qty']),
    unitPrice: readInt(json['unitPrice']),
    taxRateBps: readInt(json['taxRateBps']),
    hsn: readString(json['hsn']),
    unitLabel: readString(json['unitLabel'], 'pc'),
  );

  /// Which catalogue line this came from, for the stock count.
  final String productId;

  /// The product's name **as it was when this was sold**.
  final String name;

  /// Whole units. A stall sells pieces and packets; see the README on why
  /// there are no fractional quantities.
  final int qty;

  /// Price of one unit in minor units, as it was when this was sold.
  final int unitPrice;

  /// Tax rate in basis points, as it was when this was sold.
  final int taxRateBps;

  /// HSN/SAC or product code, copied to the receipt verbatim.
  final String hsn;

  /// `pc`, `kg`, `pack`.
  final String unitLabel;

  /// The line's money before tax is split out of or added to it.
  ///
  /// Exact: an integer price times an integer quantity.
  int get amount => unitPrice * qty;

  /// The line split into net, tax and gross under the sale's rules.
  TaxedAmount taxed(
    PriceMode mode,
    TaxRegime regime, {
    bool interState = false,
  }) => splitTax(
    amount: amount,
    rateBps: taxRateBps,
    mode: mode,
    regime: regime,
    interState: interState,
  );

  bool get isValid =>
      productId.isNotEmpty &&
      name.trim().isNotEmpty &&
      qty > 0 &&
      qty <= maxQty &&
      unitPrice > 0 &&
      unitPrice * qty <= maxAmountMinor &&
      taxRateBps >= 0 &&
      taxRateBps <= bpsPerWhole;

  SaleLine copyWith({int? qty}) => SaleLine(
    productId: productId,
    name: name,
    qty: qty ?? this.qty,
    unitPrice: unitPrice,
    taxRateBps: taxRateBps,
    hsn: hsn,
    unitLabel: unitLabel,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'productId': productId,
    'name': name,
    'qty': qty,
    'unitPrice': unitPrice,
    'taxRateBps': taxRateBps,
    'hsn': hsn,
    'unitLabel': unitLabel,
  };
}

/// One tender against a receipt. A sale may have several — half in cash, half
/// by UPI — and they must add up to the total exactly.
class Payment {
  const Payment({
    required this.method,
    required this.amount,
    this.reference = '',
  });

  factory Payment.fromJson(Map<String, Object?> json) => Payment(
    method: PayMethod.fromName(readString(json['method'])),
    amount: readInt(json['amount']),
    reference: readString(json['reference']),
  );

  final PayMethod method;

  /// Minor units. Always positive, including on a refund — the entry's kind
  /// says which way the money went.
  final int amount;

  /// The last digits of a UPI or GCash reference, typed in by the stallholder
  /// so the day's digital total can be matched against the payment app.
  final String reference;

  Map<String, Object?> toJson() => <String, Object?>{
    'method': method.name,
    'amount': amount,
    if (reference.isNotEmpty) 'reference': reference,
  };
}

/// One numbered entry in the journal.
class SaleEntry {
  const SaleEntry({
    required this.id,
    required this.seq,
    required this.kind,
    required this.at,
    required this.sessionId,
    required this.regime,
    required this.priceMode,
    this.lines = const <SaleLine>[],
    this.payments = const <Payment>[],
    this.interState = false,
    this.refEntryId = '',
    this.refSeq = 0,
    this.customerName = '',
    this.customerTaxId = '',
    this.note = '',
  });

  factory SaleEntry.fromJson(Map<String, Object?> json) => SaleEntry(
    id: readString(json['id']),
    seq: readInt(json['seq']),
    kind: EntryKind.fromName(readString(json['kind'])),
    at: readTime(json['at'], unknownTime),
    sessionId: readString(json['sessionId']),
    regime: TaxRegime.fromName(readString(json['regime'])),
    priceMode: PriceMode.fromName(readString(json['priceMode'])),
    lines: <SaleLine>[
      for (final line in readMaps(json['lines'])) SaleLine.fromJson(line),
    ],
    payments: <Payment>[
      for (final p in readMaps(json['payments'])) Payment.fromJson(p),
    ],
    interState: readBool(json['interState']),
    refEntryId: readString(json['refEntryId']),
    refSeq: readInt(json['refSeq']),
    customerName: readString(json['customerName']),
    customerTaxId: readString(json['customerTaxId']),
    note: readString(json['note']),
  );

  /// Unique inside this register.
  final String id;

  /// Position in the one gapless receipt series. Every entry gets a number,
  /// refunds and cancellations included, because a correction is a document
  /// too.
  final int seq;

  final EntryKind kind;

  /// When it was rung up, on the phone's own clock.
  final DateTime at;

  /// The trading day it belongs to.
  final String sessionId;

  /// The tax rules this receipt was printed under, frozen.
  final TaxRegime regime;

  /// Whether the frozen prices included tax.
  final PriceMode priceMode;

  /// Goods. Empty on a cancellation, which cancels the whole referenced
  /// receipt rather than listing anything itself.
  final List<SaleLine> lines;

  /// How the money moved. Empty on a cancellation.
  final List<Payment> payments;

  /// India: place of supply outside the stall's own state, so IGST.
  final bool interState;

  /// For a refund or cancellation, the receipt being corrected.
  final String refEntryId;

  /// The corrected receipt's number, kept so a printed credit note can name it
  /// even if the journal is read on its own.
  final int refSeq;

  /// Optional. A Philippine official receipt has a space for the buyer; an
  /// Indian B2B invoice needs the buyer's name and GSTIN.
  final String customerName;

  /// The buyer's GSTIN or TIN, if they asked for it on the receipt.
  final String customerTaxId;

  /// Why, for a refund or cancellation.
  final String note;

  /// True for an entry that gives money back rather than takes it.
  bool get isNegative => kind == EntryKind.refund;

  /// The receipt's money, line by line and then added up.
  ///
  /// Sign follows the kind: a refund's totals are negative, so the day's
  /// takings are a plain sum over the journal with no special cases.
  TaxedAmount get taxed {
    var total = TaxedAmount.zero;
    for (final line in lines) {
      total = total.plus(line.taxed(priceMode, regime, interState: interState));
    }
    return isNegative ? total.negated : total;
  }

  /// Tax broken down by rate, for the receipt's tax table.
  TaxSummary get taxSummary => TaxSummary.of(<MapEntry<int, TaxedAmount>>[
    for (final line in lines)
      MapEntry<int, TaxedAmount>(
        line.taxRateBps,
        isNegative
            ? line.taxed(priceMode, regime, interState: interState).negated
            : line.taxed(priceMode, regime, interState: interState),
      ),
  ]);

  /// What the customer pays (or is given back), always positive.
  int get grossAbs {
    var total = 0;
    for (final line in lines) {
      total += line.taxed(priceMode, regime, interState: interState).gross;
    }
    return total;
  }

  /// The tenders added up, always positive.
  int get paidAbs {
    var total = 0;
    for (final payment in payments) {
      total += payment.amount;
    }
    return total;
  }

  /// A receipt whose tenders do not add up to its total is not a receipt.
  /// Checked before anything reaches the journal.
  bool get isBalanced => paidAbs == grossAbs;

  /// The money for one tender method, signed the way the journal counts it.
  int signedAmountFor(PayMethod method) {
    var total = 0;
    for (final payment in payments) {
      if (payment.method == method) total += payment.amount;
    }
    return isNegative ? -total : total;
  }

  /// Units of [productId] on this entry, 0 if it is not on it.
  int qtyOf(String productId) {
    var total = 0;
    for (final line in lines) {
      if (line.productId == productId) total += line.qty;
    }
    return total;
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'seq': seq,
    'kind': kind.name,
    'at': at.toIso8601String(),
    'sessionId': sessionId,
    'regime': regime.name,
    'priceMode': priceMode.name,
    'lines': <Object?>[for (final line in lines) line.toJson()],
    'payments': <Object?>[for (final p in payments) p.toJson()],
    if (interState) 'interState': true,
    if (refEntryId.isNotEmpty) 'refEntryId': refEntryId,
    if (refSeq != 0) 'refSeq': refSeq,
    if (customerName.isNotEmpty) 'customerName': customerName,
    if (customerTaxId.isNotEmpty) 'customerTaxId': customerTaxId,
    if (note.isNotEmpty) 'note': note,
  };

  @override
  String toString() => 'SaleEntry(#$seq ${kind.name}, ${lines.length} lines)';
}

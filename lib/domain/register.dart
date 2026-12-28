/// The register: the stall's settings, its catalogue, its trading days and its
/// append-only sales journal, as one immutable document.
///
/// Every rule about what may go into the journal lives here, in pure Dart, so
/// the rules can be tested without a phone and so there is exactly one door
/// into the record. The UI cannot write a receipt that breaks them; it can
/// only ask and be told why not.
///
/// Pure Dart.
library;

import 'catalog.dart';
import 'money.dart';
import 'sale.dart';
import 'stored.dart';
import 'tally.dart';
import 'tax.dart';

/// The answer to any request to add something to the journal.
///
/// Either a new register with the entry appended, or a reason in words the
/// stallholder can act on. Never both, and never a silent failure.
class AppendResult {
  const AppendResult.ok(Register this.register, SaleEntry this.entry)
    : error = null;
  const AppendResult.refused(this.error) : register = null, entry = null;

  final Register? register;
  final SaleEntry? entry;
  final String? error;

  bool get ok => error == null;
}

/// Everything the stall knows.
class Register {
  const Register({
    this.stallName = '',
    this.stallCode = 'S1',
    this.taxId = '',
    this.address = '',
    this.currency = Currency.inr,
    this.regime = TaxRegime.none,
    this.priceMode = PriceMode.inclusive,
    this.defaultTaxRateBps = 0,
    this.receiptFooter = '',
    this.products = const <Product>[],
    this.entries = const <SaleEntry>[],
    this.sessions = const <DaySession>[],
  });

  /// A brand-new register, before the stallholder has typed anything.
  static const Register empty = Register();

  factory Register.fromJson(Object? raw) {
    if (raw is! Map<String, Object?>) return Register.empty;
    return Register(
      stallName: readString(raw['stallName']),
      stallCode: readString(raw['stallCode'], 'S1'),
      taxId: readString(raw['taxId']),
      address: readString(raw['address']),
      currency: Currency.fromCode(readString(raw['currency'])),
      regime: TaxRegime.fromName(readString(raw['regime'])),
      priceMode: PriceMode.fromName(readString(raw['priceMode'])),
      defaultTaxRateBps: readInt(raw['defaultTaxRateBps']),
      receiptFooter: readString(raw['receiptFooter']),
      products: <Product>[
        for (final p in readMaps(raw['products'])) Product.fromJson(p),
      ],
      entries: <SaleEntry>[
        for (final e in readMaps(raw['entries'])) SaleEntry.fromJson(e),
      ],
      sessions: <DaySession>[
        for (final s in readMaps(raw['sessions'])) DaySession.fromJson(s),
      ],
    );
  }

  /// Printed at the top of every receipt.
  final String stallName;

  /// A short code for this stall, used as the receipt-number prefix so two
  /// stalls at the same fair never print the same number.
  final String stallCode;

  /// GSTIN (India) or TIN (Philippines). Free text, printed as entered.
  final String taxId;

  /// Stall or business address, printed under the name.
  final String address;

  final Currency currency;

  final TaxRegime regime;

  final PriceMode priceMode;

  /// The rate offered when a new catalogue line is added, so a stall on one
  /// rate types it once.
  final int defaultTaxRateBps;

  /// Whatever the stall is required or wants to print at the bottom — a
  /// permit number, an ATP or registration line, a thank-you. Entered by the
  /// stallholder, because the wording and the numbers differ by registration
  /// and change over time.
  final String receiptFooter;

  final List<Product> products;

  /// The journal, oldest first. Append-only.
  final List<SaleEntry> entries;

  /// Trading days, oldest first.
  final List<DaySession> sessions;

  Register copyWith({
    String? stallName,
    String? stallCode,
    String? taxId,
    String? address,
    Currency? currency,
    TaxRegime? regime,
    PriceMode? priceMode,
    int? defaultTaxRateBps,
    String? receiptFooter,
    List<Product>? products,
    List<SaleEntry>? entries,
    List<DaySession>? sessions,
  }) => Register(
    stallName: stallName ?? this.stallName,
    stallCode: stallCode ?? this.stallCode,
    taxId: taxId ?? this.taxId,
    address: address ?? this.address,
    currency: currency ?? this.currency,
    regime: regime ?? this.regime,
    priceMode: priceMode ?? this.priceMode,
    defaultTaxRateBps: defaultTaxRateBps ?? this.defaultTaxRateBps,
    receiptFooter: receiptFooter ?? this.receiptFooter,
    products: products ?? this.products,
    entries: entries ?? this.entries,
    sessions: sessions ?? this.sessions,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'stallName': stallName,
    'stallCode': stallCode,
    'taxId': taxId,
    'address': address,
    'currency': currency.code,
    'regime': regime.name,
    'priceMode': priceMode.name,
    'defaultTaxRateBps': defaultTaxRateBps,
    'receiptFooter': receiptFooter,
    'products': <Object?>[for (final p in products) p.toJson()],
    'entries': <Object?>[for (final e in entries) e.toJson()],
    'sessions': <Object?>[for (final s in sessions) s.toJson()],
  };

  // ---------------------------------------------------------------- catalogue

  Product? productById(String id) {
    for (final p in products) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// The catalogue lines the till shows, in the order they were added.
  List<Product> get sellableProducts => <Product>[
    for (final p in products)
      if (!p.archived) p,
  ];

  Register withProduct(Product product) {
    final next = <Product>[];
    var replaced = false;
    for (final p in products) {
      if (p.id == product.id) {
        next.add(product);
        replaced = true;
      } else {
        next.add(p);
      }
    }
    if (!replaced) next.add(product);
    return copyWith(products: next);
  }

  /// Removes a catalogue line outright. Only allowed while it has never been
  /// sold — a product named on a receipt must stay, or the journal would
  /// point at nothing. Sold-out lines are archived instead.
  Register withoutProduct(String productId) {
    if (grossSoldQty(productId) != 0) return this;
    return copyWith(
      products: <Product>[
        for (final p in products)
          if (p.id != productId) p,
      ],
    );
  }

  // ----------------------------------------------------------------- journal

  /// The number the next entry will carry. One gapless series per register,
  /// shared by receipts, refunds and cancellations.
  int get nextSeq => entries.length + 1;

  /// The receipt number as it is printed, e.g. `S1-0007`.
  String receiptNumber(int seq) =>
      '$stallCode-${seq.toString().padLeft(4, '0')}';

  SaleEntry? entryById(String id) {
    for (final e in entries) {
      if (e.id == id) return e;
    }
    return null;
  }

  /// Ids of receipts that have been cancelled, derived from the cancellation
  /// entries themselves rather than stored on the receipt — the receipt is
  /// never touched again once it is written.
  Set<String> get cancelledEntryIds => <String>{
    for (final e in entries)
      if (e.kind == EntryKind.cancellation && e.refEntryId.isNotEmpty)
        e.refEntryId,
  };

  bool isCancelled(String entryId) => cancelledEntryIds.contains(entryId);

  /// The refund entries raised against one receipt.
  List<SaleEntry> refundsFor(String saleId) => <SaleEntry>[
    for (final e in entries)
      if (e.kind == EntryKind.refund && e.refEntryId == saleId) e,
  ];

  /// Units of one product already given back against one receipt.
  int refundedQty(String saleId, String productId) {
    var total = 0;
    for (final refund in refundsFor(saleId)) {
      total += refund.qtyOf(productId);
    }
    return total;
  }

  /// Units of one product on a receipt that could still be given back.
  int refundableQty(String saleId, String productId) {
    final sale = entryById(saleId);
    if (sale == null || sale.kind != EntryKind.sale) return 0;
    if (isCancelled(saleId)) return 0;
    return sale.qtyOf(productId) - refundedQty(saleId, productId);
  }

  /// What giving these units back off this receipt is worth, in minor units.
  ///
  /// Priced from the original receipt's frozen lines and rules, so a refund is
  /// always worth exactly what was charged. Units beyond what is still
  /// refundable are ignored here; [refundSale] is what refuses them.
  int refundGross(String saleId, Map<String, int> qtyByProduct) {
    final sale = entryById(saleId);
    if (sale == null || sale.kind != EntryKind.sale) return 0;
    var total = 0;
    for (final line in sale.lines) {
      final want = qtyByProduct[line.productId] ?? 0;
      if (want <= 0) continue;
      final allowed = refundableQty(saleId, line.productId);
      final qty = want > allowed ? allowed : want;
      if (qty <= 0) continue;
      total += line
          .copyWith(qty: qty)
          .taxed(sale.priceMode, sale.regime, interState: sale.interState)
          .gross;
    }
    return total;
  }

  /// What a receipt is still worth after the refunds raised against it, in
  /// minor units.
  int outstandingGross(String saleId) {
    final sale = entryById(saleId);
    if (sale == null || isCancelled(saleId)) return 0;
    var total = sale.grossAbs;
    for (final refund in refundsFor(saleId)) {
      total -= refund.grossAbs;
    }
    return total;
  }

  // ------------------------------------------------------------------- days

  /// The day currently trading, if any.
  DaySession? get currentSession {
    for (final s in sessions.reversed) {
      if (s.isOpen) return s;
    }
    return null;
  }

  DaySession? sessionById(String id) {
    for (final s in sessions) {
      if (s.id == id) return s;
    }
    return null;
  }

  Register withSession(DaySession session) {
    final next = <DaySession>[];
    var replaced = false;
    for (final s in sessions) {
      if (s.id == session.id) {
        next.add(session);
        replaced = true;
      } else {
        next.add(s);
      }
    }
    if (!replaced) next.add(session);
    return copyWith(sessions: next);
  }

  /// Opens a trading day. Refused while another day is still open, because
  /// two open days would make "which till does this sale belong to?"
  /// ambiguous and the tally meaningless.
  Register? openDay({
    required String id,
    required String label,
    required DateTime at,
    int openingFloat = 0,
  }) {
    if (currentSession != null) return null;
    if (openingFloat < 0 || openingFloat > maxAmountMinor) return null;
    return withSession(
      DaySession(
        id: id,
        label: label.trim().isEmpty
            ? 'Day ${sessions.length + 1}'
            : label.trim(),
        openedAt: at,
        openingFloat: openingFloat,
      ),
    );
  }

  /// Closes the open trading day against what was counted. Refused when no
  /// day is open.
  Register? closeDay({
    required DateTime at,
    Map<PayMethod, int> counted = const <PayMethod, int>{},
    String note = '',
  }) {
    final session = currentSession;
    if (session == null) return null;
    for (final value in counted.values) {
      if (value < 0 || value > maxAmountMinor) return null;
    }
    return withSession(
      session.copyWith(
        closedAt: at,
        counted: Map<PayMethod, int>.unmodifiable(counted),
        note: note.trim(),
      ),
    );
  }

  /// The day-close figures for one trading day, recomputed from the journal.
  DayTally tallyFor(DaySession session) => buildDayTally(
    session: session,
    entries: entries,
    cancelledEntryIds: cancelledEntryIds,
  );

  // ------------------------------------------------------------------ stock

  /// Units of a product on receipts that still count, before refunds.
  int grossSoldQty(String productId) {
    final cancelled = cancelledEntryIds;
    var total = 0;
    for (final e in entries) {
      if (e.kind != EntryKind.sale || cancelled.contains(e.id)) continue;
      total += e.qtyOf(productId);
    }
    return total;
  }

  /// Units of a product gone from the table: sold, less refunded, ignoring
  /// cancelled receipts completely.
  int netSoldQty(String productId) {
    final cancelled = cancelledEntryIds;
    var total = 0;
    for (final e in entries) {
      if (cancelled.contains(e.id)) continue;
      switch (e.kind) {
        case EntryKind.sale:
          total += e.qtyOf(productId);
        case EntryKind.refund:
          // A refund against a cancelled receipt cannot exist, so this is
          // always a refund of stock that really went out.
          total -= e.qtyOf(productId);
        case EntryKind.cancellation:
          break;
      }
    }
    return total;
  }

  /// What one product brought in, net of refunds, in minor units.
  int netTakingsFor(String productId) {
    final cancelled = cancelledEntryIds;
    var total = 0;
    for (final e in entries) {
      if (cancelled.contains(e.id) || e.kind == EntryKind.cancellation) {
        continue;
      }
      for (final line in e.lines) {
        if (line.productId != productId) continue;
        final gross = line
            .taxed(e.priceMode, e.regime, interState: e.interState)
            .gross;
        total += e.isNegative ? -gross : gross;
      }
    }
    return total;
  }

  /// Brought, sold and left for every catalogue line, biggest seller first.
  List<StockLine> stockLines() {
    final lines = <StockLine>[
      for (final p in products)
        StockLine(
          product: p,
          sold: netSoldQty(p.id),
          grossTakings: netTakingsFor(p.id),
        ),
    ];
    lines.sort((a, b) {
      final bySold = b.sold.compareTo(a.sold);
      return bySold != 0 ? bySold : a.product.name.compareTo(b.product.name);
    });
    return lines;
  }

  /// The whole fair, by rate — what the stall has to carry into a GST return
  /// or a BIR book once it is back on a connection.
  TaxSummary get taxSummary {
    final cancelled = cancelledEntryIds;
    return TaxSummary.of(<MapEntry<int, TaxedAmount>>[
      for (final e in entries)
        if (!cancelled.contains(e.id) && e.kind != EntryKind.cancellation)
          for (final line in e.lines)
            MapEntry<int, TaxedAmount>(
              line.taxRateBps,
              e.isNegative
                  ? line
                        .taxed(e.priceMode, e.regime, interState: e.interState)
                        .negated
                  : line.taxed(e.priceMode, e.regime, interState: e.interState),
            ),
    ]);
  }

  // --------------------------------------------------------------- writing

  /// Rings up a sale.
  ///
  /// [lines] carry the frozen price and rate; build them with [cartLine] so
  /// they always match the catalogue at this moment. [payments] must add up
  /// to the receipt total exactly — a till that lets the tenders disagree
  /// with the total cannot be reconciled at the close.
  AppendResult ringUp({
    required String id,
    required DateTime at,
    required List<SaleLine> lines,
    required List<Payment> payments,
    bool interState = false,
    String customerName = '',
    String customerTaxId = '',
    String note = '',
  }) {
    final session = currentSession;
    if (session == null) {
      return const AppendResult.refused('Open the day before selling.');
    }
    if (lines.isEmpty) {
      return const AppendResult.refused('Nothing on the receipt.');
    }
    final seen = <String>{};
    for (final line in lines) {
      if (!line.isValid) {
        return AppendResult.refused('Check the line for ${line.name}.');
      }
      if (!seen.add(line.productId)) {
        return AppendResult.refused('${line.name} is on the receipt twice.');
      }
    }

    final entry = SaleEntry(
      id: id,
      seq: nextSeq,
      kind: EntryKind.sale,
      at: at,
      sessionId: session.id,
      regime: regime,
      priceMode: priceMode,
      lines: List<SaleLine>.unmodifiable(lines),
      payments: List<Payment>.unmodifiable(payments),
      interState: interState,
      customerName: customerName.trim(),
      customerTaxId: customerTaxId.trim(),
      note: note.trim(),
    );
    if (entry.grossAbs <= 0 || entry.grossAbs > maxAmountMinor) {
      return const AppendResult.refused('That total is not a sale.');
    }
    if (!entry.isBalanced) {
      return const AppendResult.refused(
        'The payments do not add up to the total.',
      );
    }
    return AppendResult.ok(
      copyWith(entries: <SaleEntry>[...entries, entry]),
      entry,
    );
  }

  /// Gives part or all of a receipt back.
  ///
  /// [qtyByProduct] says how many of each line to return; the price and the
  /// tax rate are copied from the original receipt, never from today's
  /// catalogue, so a refund is always worth what was actually charged.
  AppendResult refundSale({
    required String id,
    required DateTime at,
    required String saleId,
    required Map<String, int> qtyByProduct,
    required List<Payment> payments,
    String note = '',
  }) {
    final session = currentSession;
    if (session == null) {
      return const AppendResult.refused('Open the day before refunding.');
    }
    final sale = entryById(saleId);
    if (sale == null || sale.kind != EntryKind.sale) {
      return const AppendResult.refused('That receipt is not in the register.');
    }
    if (isCancelled(saleId)) {
      return const AppendResult.refused(
        'That receipt was cancelled — there is nothing to give back.',
      );
    }

    final lines = <SaleLine>[];
    for (final original in sale.lines) {
      final want = qtyByProduct[original.productId] ?? 0;
      if (want <= 0) continue;
      final allowed = refundableQty(saleId, original.productId);
      if (want > allowed) {
        return AppendResult.refused(
          allowed == 0
              ? '${original.name} has already been given back.'
              : 'Only $allowed ${original.name} left to give back.',
        );
      }
      lines.add(original.copyWith(qty: want));
    }
    if (lines.isEmpty) {
      return const AppendResult.refused('Pick what is being given back.');
    }

    final entry = SaleEntry(
      id: id,
      seq: nextSeq,
      kind: EntryKind.refund,
      at: at,
      sessionId: session.id,
      // The original receipt's rules, not today's settings.
      regime: sale.regime,
      priceMode: sale.priceMode,
      lines: List<SaleLine>.unmodifiable(lines),
      payments: List<Payment>.unmodifiable(payments),
      interState: sale.interState,
      refEntryId: sale.id,
      refSeq: sale.seq,
      customerName: sale.customerName,
      note: note.trim(),
    );
    if (!entry.isBalanced) {
      return const AppendResult.refused(
        'The money given back does not add up to the refund.',
      );
    }
    return AppendResult.ok(
      copyWith(entries: <SaleEntry>[...entries, entry]),
      entry,
    );
  }

  /// Cancels a whole receipt rung up by mistake.
  ///
  /// Only while the day it belongs to is still open. Once a day is closed its
  /// tally is settled, and reaching back into it would change a figure the
  /// stallholder has already counted and signed off; after the close the way
  /// to undo a sale is a refund, which lands in today's till where the money
  /// actually moves.
  AppendResult cancelSale({
    required String id,
    required DateTime at,
    required String saleId,
    String note = '',
  }) {
    final session = currentSession;
    if (session == null) {
      return const AppendResult.refused('Open the day before cancelling.');
    }
    final sale = entryById(saleId);
    if (sale == null || sale.kind != EntryKind.sale) {
      return const AppendResult.refused('That receipt is not in the register.');
    }
    if (sale.sessionId != session.id) {
      return const AppendResult.refused(
        'That day is closed. Give a refund instead.',
      );
    }
    if (isCancelled(saleId)) {
      return const AppendResult.refused('Already cancelled.');
    }
    if (refundsFor(saleId).isNotEmpty) {
      return const AppendResult.refused(
        'Part of that receipt has been refunded, so it cannot be cancelled.',
      );
    }

    final entry = SaleEntry(
      id: id,
      seq: nextSeq,
      kind: EntryKind.cancellation,
      at: at,
      sessionId: session.id,
      regime: sale.regime,
      priceMode: sale.priceMode,
      refEntryId: sale.id,
      refSeq: sale.seq,
      note: note.trim(),
    );
    return AppendResult.ok(
      copyWith(entries: <SaleEntry>[...entries, entry]),
      entry,
    );
  }

  /// Builds a receipt line from a catalogue line, freezing everything the
  /// money depends on.
  SaleLine cartLine(Product product, int qty) => SaleLine(
    productId: product.id,
    name: product.name.trim(),
    qty: qty,
    unitPrice: product.unitPrice,
    taxRateBps: regime == TaxRegime.none ? 0 : product.taxRateBps,
    hsn: product.hsn.trim(),
    unitLabel: product.unitLabel,
  );
}

/// Trading days and the day-close tally.
///
/// A fair runs for two or five days and the stall settles up at the end of
/// each one: count the cash box, open the UPI and GCash apps, and see whether
/// the three numbers agree with the register. That comparison is the whole
/// point of a POS at a mela — without it a missing note is noticed weeks
/// later, if at all.
///
/// Once a day is closed nothing in it can change. A sale rung up inside a
/// closed day cannot be cancelled afterwards; it has to be refunded, and the
/// refund lands in the day that is open now. That is both how a till works and
/// what keeps a closed day's tally true for good.
///
/// Pure Dart.
library;

import 'money.dart';
import 'sale.dart';
import 'stored.dart';
import 'tax.dart';

/// One trading day at one stall.
class DaySession {
  const DaySession({
    required this.id,
    required this.label,
    required this.openedAt,
    this.openingFloat = 0,
    this.closedAt,
    this.counted = const <PayMethod, int>{},
    this.note = '',
  });

  factory DaySession.fromJson(Map<String, Object?> json) {
    final counted = <PayMethod, int>{};
    readMap(json['counted']).forEach((key, value) {
      if (value is num) counted[PayMethod.fromName(key)] = value.toInt();
    });
    return DaySession(
      id: readString(json['id']),
      label: readString(json['label']),
      openedAt: readTime(json['openedAt'], unknownTime),
      openingFloat: readInt(json['openingFloat']),
      closedAt: readTimeOrNull(json['closedAt']),
      counted: Map<PayMethod, int>.unmodifiable(counted),
      note: readString(json['note']),
    );
  }

  final String id;

  /// What the stallholder calls this day: "Day 1", "Saturday", "Surajkund".
  final String label;

  final DateTime openedAt;

  /// The change float put into the cash box before the first sale.
  final int openingFloat;

  /// Null while the day is still trading.
  final DateTime? closedAt;

  /// What was actually counted at the close, per method. A method missing
  /// from the map was not counted, which is different from counting zero.
  final Map<PayMethod, int> counted;

  /// Free text written at the close — "₹200 short, think I gave wrong
  /// change".
  final String note;

  bool get isOpen => closedAt == null;

  DaySession copyWith({
    String? label,
    int? openingFloat,
    DateTime? closedAt,
    Map<PayMethod, int>? counted,
    String? note,
  }) => DaySession(
    id: id,
    label: label ?? this.label,
    openedAt: openedAt,
    openingFloat: openingFloat ?? this.openingFloat,
    closedAt: closedAt ?? this.closedAt,
    counted: counted ?? this.counted,
    note: note ?? this.note,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'label': label,
    'openedAt': openedAt.toIso8601String(),
    'openingFloat': openingFloat,
    if (closedAt != null) 'closedAt': closedAt!.toIso8601String(),
    if (counted.isNotEmpty)
      'counted': <String, Object?>{
        for (final e in counted.entries) e.key.name: e.value,
      },
    if (note.isNotEmpty) 'note': note,
  };
}

/// One method's line in the day-close tally.
class MethodTally {
  const MethodTally({
    required this.method,
    required this.expected,
    required this.counted,
  });

  final PayMethod method;

  /// What the register says should be there, in minor units. For cash this
  /// includes the opening float; for everything else it is the day's takings.
  final int expected;

  /// What was counted, or null if this method was not counted.
  final int? counted;

  /// Counted minus expected: positive is over, negative is short. Null until
  /// it has been counted.
  int? get variance => counted == null ? null : counted! - expected;

  /// True only when it has been counted and matches to the paise.
  bool get reconciles => variance == 0;
}

/// The whole day, added up and compared.
///
/// Built by [buildDayTally] from the session and the entries belonging to it,
/// so it is a pure function of the journal and can be recomputed at any time
/// from the stored register.
class DayTally {
  const DayTally({
    required this.session,
    required this.methods,
    required this.saleCount,
    required this.refundCount,
    required this.cancellationCount,
    required this.taxSummary,
    required this.itemsSold,
  });

  final DaySession session;

  /// One line per tender method that either took money or was counted.
  final List<MethodTally> methods;

  /// Receipts that still count — cancelled ones are not included.
  final int saleCount;

  final int refundCount;

  final int cancellationCount;

  /// Net taxable value, tax and gross for the day, by rate.
  final TaxSummary taxSummary;

  /// Units sold across every receipt, net of refunds.
  final int itemsSold;

  /// The day's takings — net of refunds, excluding the opening float.
  int get takings {
    var total = 0;
    for (final line in methods) {
      total += line.expected;
    }
    return total - session.openingFloat;
  }

  /// What should be in the cash box, float included.
  int get expectedCash {
    for (final line in methods) {
      if (line.method.isCash) return line.expected;
    }
    return session.openingFloat;
  }

  /// Takings that did not come through the cash box.
  int get digitalTakings => takings - (expectedCash - session.openingFloat);

  /// Every method that was counted agrees with the register.
  bool get reconciles =>
      methods.every((line) => line.counted == null || line.reconciles);

  /// Methods that were counted and disagree.
  List<MethodTally> get discrepancies => <MethodTally>[
    for (final line in methods)
      if (line.counted != null && !line.reconciles) line,
  ];

  /// Over or short across every counted method. Methods that were not counted
  /// contribute nothing.
  int get netVariance {
    var total = 0;
    for (final line in methods) {
      total += line.variance ?? 0;
    }
    return total;
  }
}

/// Adds up one trading day.
///
/// [entries] may be the whole journal; entries from other days are skipped, so
/// callers never have to filter first and so never filter it differently.
/// Cancelled receipts contribute nothing: not their money, not their stock,
/// not their place in the sale count.
DayTally buildDayTally({
  required DaySession session,
  required Iterable<SaleEntry> entries,
  Set<String> cancelledEntryIds = const <String>{},
}) {
  final mine = <SaleEntry>[
    for (final e in entries)
      if (e.sessionId == session.id) e,
  ];

  final takingsByMethod = <PayMethod, int>{};
  final taxLines = <MapEntry<int, TaxedAmount>>[];
  var saleCount = 0;
  var refundCount = 0;
  var cancellationCount = 0;
  var itemsSold = 0;

  for (final entry in mine) {
    if (entry.kind == EntryKind.cancellation) {
      cancellationCount++;
      continue;
    }
    if (cancelledEntryIds.contains(entry.id)) continue;

    switch (entry.kind) {
      case EntryKind.sale:
        saleCount++;
      case EntryKind.refund:
        refundCount++;
      case EntryKind.cancellation:
        break; // handled above
    }

    for (final payment in entry.payments) {
      takingsByMethod[payment.method] =
          (takingsByMethod[payment.method] ?? 0) +
          (entry.isNegative ? -payment.amount : payment.amount);
    }
    for (final line in entry.lines) {
      final taxed = line.taxed(
        entry.priceMode,
        entry.regime,
        interState: entry.interState,
      );
      taxLines.add(
        MapEntry<int, TaxedAmount>(
          line.taxRateBps,
          entry.isNegative ? taxed.negated : taxed,
        ),
      );
      itemsSold += entry.isNegative ? -line.qty : line.qty;
    }
  }

  final methods = <MethodTally>[];
  for (final method in PayMethod.values) {
    final took = takingsByMethod[method] ?? 0;
    final counted = session.counted[method];
    if (took == 0 &&
        counted == null &&
        !(method.isCash && session.openingFloat != 0)) {
      continue; // nothing came in this way and nobody counted it
    }
    methods.add(
      MethodTally(
        method: method,
        expected: method.isCash ? session.openingFloat + took : took,
        counted: counted,
      ),
    );
  }

  return DayTally(
    session: session,
    methods: methods,
    saleCount: saleCount,
    refundCount: refundCount,
    cancellationCount: cancellationCount,
    taxSummary: TaxSummary.of(taxLines),
    itemsSold: itemsSold,
  );
}

/// `1 receipt`, `2 receipts` — one place for the plural so no screen gets it
/// wrong on the day a stall makes its first sale.
String countOf(int n, String singular, [String? plural]) =>
    '$n ${n == 1 ? singular : plural ?? '${singular}s'}';

/// Renders a tally as the plain text a stallholder photographs or pastes into
/// a message at the end of the day.
String formatTally(DayTally tally, Currency currency, {String stallName = ''}) {
  String money(int minor) => formatMoney(minor, currency);
  final out = StringBuffer();
  if (stallName.isNotEmpty) out.writeln(stallName);
  out.writeln('Day close — ${tally.session.label}');
  out.writeln(
    tally.session.isOpen
        ? 'Still trading'
        : 'Closed ${_stamp(tally.session.closedAt!)}',
  );
  out.writeln('');
  out.writeln(
    'Receipts: ${tally.saleCount}   Refunds: ${tally.refundCount}'
    '   Cancelled: ${tally.cancellationCount}',
  );
  out.writeln('Items sold: ${tally.itemsSold}');
  out.writeln('Takings: ${money(tally.takings)}');
  final tax = tally.taxSummary.total;
  if (tax.tax != 0) {
    out.writeln('  of which tax: ${money(tax.tax)}');
  }
  out.writeln('');
  for (final line in tally.methods) {
    out.writeln(line.method.label);
    out.writeln('  expected ${money(line.expected)}');
    if (line.counted != null) {
      out.writeln('  counted  ${money(line.counted!)}');
      final variance = line.variance!;
      out.writeln(
        '  ${variance == 0
            ? 'matches'
            : variance > 0
            ? 'over ${money(variance)}'
            : 'short ${money(-variance)}'}',
      );
    } else {
      out.writeln('  not counted');
    }
  }
  if (tally.session.note.isNotEmpty) {
    out.writeln('');
    out.writeln('Note: ${tally.session.note}');
  }
  return out.toString();
}

String _stamp(DateTime at) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${at.year}-${two(at.month)}-${two(at.day)} '
      '${two(at.hour)}:${two(at.minute)}';
}

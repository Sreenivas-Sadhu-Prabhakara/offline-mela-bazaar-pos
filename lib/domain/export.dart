/// Getting the fair's record off the phone.
///
/// This is what "sync once back online" means here: **files the stallholder
/// carries**, not a connection. The app has no server and opens no socket.
/// When the stall is back on a signal the stallholder mails or messages these
/// three files to themselves, their accountant or their filing software.
///
/// Amounts are written as plain decimals (`450.00`) so a spreadsheet reads
/// them back as numbers, and every figure is derived from the journal, so the
/// export and the receipts can never disagree.
///
/// Pure Dart.
library;

import 'money.dart';
import 'register.dart';

/// One row per receipt line: the whole journal, flat.
String salesCsv(Register register) {
  final cancelled = register.cancelledEntryIds;
  final rows = <List<String>>[
    <String>[
      'receipt_no',
      'datetime',
      'day',
      'kind',
      'status',
      'against_receipt_no',
      'product',
      'hsn_or_code',
      'qty',
      'unit',
      'unit_price',
      'tax_rate_percent',
      'taxable_value',
      'tax',
      'cgst',
      'sgst',
      'igst',
      'gross',
      'customer',
      'customer_tax_id',
      'note',
    ],
  ];

  for (final entry in register.entries) {
    final day = register.sessionById(entry.sessionId)?.label ?? '';
    final status = cancelled.contains(entry.id) ? 'cancelled' : 'counted';
    final against = entry.refSeq == 0
        ? ''
        : register.receiptNumber(entry.refSeq);
    if (entry.lines.isEmpty) {
      rows.add(<String>[
        register.receiptNumber(entry.seq),
        entry.at.toIso8601String(),
        day,
        entry.kind.name,
        status,
        against,
        '',
        '',
        '',
        '',
        '',
        '',
        '',
        '',
        '',
        '',
        '',
        '',
        entry.customerName,
        entry.customerTaxId,
        entry.note,
      ]);
      continue;
    }
    for (final line in entry.lines) {
      final taxed = line.taxed(
        entry.priceMode,
        entry.regime,
        interState: entry.interState,
      );
      final signed = entry.isNegative ? taxed.negated : taxed;
      final qty = entry.isNegative ? -line.qty : line.qty;
      rows.add(<String>[
        register.receiptNumber(entry.seq),
        entry.at.toIso8601String(),
        day,
        entry.kind.name,
        status,
        against,
        line.name,
        line.hsn,
        '$qty',
        line.unitLabel,
        minorToDecimalString(line.unitPrice),
        formatRateBps(line.taxRateBps).replaceAll('%', ''),
        minorToDecimalString(signed.net),
        minorToDecimalString(signed.tax),
        minorToDecimalString(signed.cgst),
        minorToDecimalString(signed.sgst),
        minorToDecimalString(signed.igst),
        minorToDecimalString(signed.gross),
        entry.customerName,
        entry.customerTaxId,
        entry.note,
      ]);
    }
  }
  return _csv(rows);
}

/// One row per tax rate: what a GST return or a BIR book needs.
String taxSummaryCsv(Register register) {
  final summary = register.taxSummary;
  final rows = <List<String>>[
    <String>[
      'tax_rate_percent',
      'taxable_value',
      'cgst',
      'sgst',
      'igst',
      'total_tax',
      'gross',
    ],
  ];
  for (final rate in summary.rates) {
    final slab = summary.byRate[rate]!;
    rows.add(<String>[
      formatRateBps(rate).replaceAll('%', ''),
      minorToDecimalString(slab.net),
      minorToDecimalString(slab.cgst),
      minorToDecimalString(slab.sgst),
      minorToDecimalString(slab.igst),
      minorToDecimalString(slab.tax),
      minorToDecimalString(slab.gross),
    ]);
  }
  final total = summary.total;
  rows.add(<String>[
    'total',
    minorToDecimalString(total.net),
    minorToDecimalString(total.cgst),
    minorToDecimalString(total.sgst),
    minorToDecimalString(total.igst),
    minorToDecimalString(total.tax),
    minorToDecimalString(total.gross),
  ]);
  return _csv(rows);
}

/// One row per catalogue line: brought, sold, left, and what it earned.
String stockCsv(Register register) {
  final rows = <List<String>>[
    <String>[
      'product',
      'hsn_or_code',
      'unit',
      'unit_price',
      'tax_rate_percent',
      'brought',
      'sold_net_of_refunds',
      'remaining',
      'takings',
    ],
  ];
  for (final line in register.stockLines()) {
    rows.add(<String>[
      line.product.name,
      line.product.hsn,
      line.product.unitLabel,
      minorToDecimalString(line.product.unitPrice),
      formatRateBps(line.product.taxRateBps).replaceAll('%', ''),
      '${line.product.openingStock}',
      '${line.sold}',
      '${line.remaining}',
      minorToDecimalString(line.grossTakings),
    ]);
  }
  return _csv(rows);
}

/// A plain-text summary of the whole fair, for a message or a photograph.
String formatFairSummary(Register register) {
  String money(int minor) => formatMoney(minor, register.currency);
  final out = StringBuffer();
  out.writeln(register.stallName.isEmpty ? 'Stall' : register.stallName);
  out.writeln('Fair summary');
  out.writeln('');
  final total = register.taxSummary.total;
  out.writeln('Days traded: ${register.sessions.length}');
  out.writeln('Receipts in series: ${register.entries.length}');
  out.writeln('Takings: ${money(total.gross)}');
  if (total.tax != 0) {
    out.writeln('Taxable value: ${money(total.net)}');
    out.writeln('${register.regime.label}: ${money(total.tax)}');
  }
  out.writeln('');
  out.writeln('Sold');
  for (final line in register.stockLines()) {
    if (line.sold == 0) continue;
    out.writeln(
      '  ${line.product.name}: ${line.sold} ${line.product.unitLabel}'
      ' — ${money(line.grossTakings)}',
    );
  }
  return out.toString();
}

/// A filename the stallholder will recognise six months later.
String exportFileName(Register register, String kind, DateTime at) {
  String two(int n) => n.toString().padLeft(2, '0');
  final stall = register.stallName.isEmpty ? 'stall' : register.stallName;
  final slug = stall
      .toLowerCase()
      .replaceAll(RegExp('[^a-z0-9]+'), '-')
      .replaceAll(RegExp('^-|-\$'), '');
  final date = '${at.year}${two(at.month)}${two(at.day)}';
  return '${slug.isEmpty ? 'stall' : slug}-$kind-$date.csv';
}

/// RFC 4180 quoting: a field is quoted when it holds a comma, a quote or a
/// newline, and an embedded quote is doubled.
String _csv(List<List<String>> rows) {
  final out = StringBuffer();
  for (final row in rows) {
    out.writeln(row.map(_field).join(','));
  }
  return out.toString();
}

String _field(String value) {
  if (value.contains(',') ||
      value.contains('"') ||
      value.contains('\n') ||
      value.contains('\r')) {
    return '"${value.replaceAll('"', '""')}"';
  }
  return value;
}

/// The receipt, as plain text.
///
/// Plain text because that is what every cheap Bluetooth thermal printer at a
/// fair actually takes, and because a receipt that can be read on screen,
/// copied into a message or photographed is useful even when there is no
/// printer in the van. Default width is 32 characters, the usual 58 mm roll;
/// 42 is the 80 mm roll.
///
/// What goes on it:
///   * the stall's own name, address and tax id, exactly as entered;
///   * the receipt number from the register's one gapless series;
///   * every line with its HSN/SAC or product code, quantity and unit price;
///   * tax by rate — CGST/SGST or IGST for India, VAT for the Philippines —
///     and whether the prices shown include it;
///   * how it was paid;
///   * whatever footer the stall has entered.
///
/// What is **not** on it: nothing is invented. No permit number, no
/// accreditation number, no "this serves as your official receipt" wording
/// unless the stallholder typed it into the footer themselves, because those
/// requirements differ by registration and change over time.
///
/// Pure Dart.
library;

import 'money.dart';
import 'register.dart';
import 'sale.dart';
import 'tax.dart';

/// The usual 58 mm thermal roll.
const int narrowReceiptWidth = 32;

/// Renders one journal entry as a receipt.
String formatReceipt(
  Register register,
  SaleEntry entry, {
  int width = narrowReceiptWidth,
}) {
  final out = StringBuffer();
  String money(int minor) => formatMoneyExact(minor, register.currency);

  for (final line in _centred(register.stallName.toUpperCase(), width)) {
    out.writeln(line);
  }
  for (final line in _centred(register.address, width)) {
    out.writeln(line);
  }
  if (register.taxId.isNotEmpty) {
    final label = register.regime == TaxRegime.gstIndia ? 'GSTIN' : 'TIN';
    for (final line in _centred('$label ${register.taxId}', width)) {
      out.writeln(line);
    }
  }
  out.writeln('');
  for (final line in _centred(_title(entry), width)) {
    out.writeln(line);
  }
  out.writeln('');

  out.writeln(_row('No.', register.receiptNumber(entry.seq), width));
  out.writeln(_row('Date', _stamp(entry.at), width));
  if (entry.refSeq != 0) {
    out.writeln(_row('Against', register.receiptNumber(entry.refSeq), width));
  }
  if (entry.customerName.isNotEmpty) {
    out.writeln(_row('Customer', entry.customerName, width));
  }
  if (entry.customerTaxId.isNotEmpty) {
    out.writeln(_row('Customer tax id', entry.customerTaxId, width));
  }

  if (entry.kind == EntryKind.cancellation) {
    out.writeln('-' * width);
    for (final line in _centred('CANCELLED', width)) {
      out.writeln(line);
    }
    if (entry.note.isNotEmpty) {
      out.writeln(_wrap(entry.note, width));
    }
    out.writeln('-' * width);
    return out.toString();
  }

  out.writeln('-' * width);
  for (final line in entry.lines) {
    out.writeln(_wrap(line.name, width));
    final detail = StringBuffer();
    if (line.hsn.isNotEmpty) detail.write('${line.hsn}  ');
    detail.write('${line.qty} ${line.unitLabel} x ${money(line.unitPrice)}');
    final gross = line
        .taxed(entry.priceMode, entry.regime, interState: entry.interState)
        .gross;
    out.writeln(_row('  $detail', money(gross), width));
  }
  out.writeln('-' * width);

  final totals = entry.taxed;
  final grossAbs = entry.grossAbs;
  out.writeln(
    _row(
      entry.kind == EntryKind.refund ? 'REFUND' : 'TOTAL',
      money(grossAbs),
      width,
    ),
  );
  var units = 0;
  for (final line in entry.lines) {
    units += line.qty;
  }
  out.writeln(_row('Items', '$units', width));

  if (totals.tax != 0) {
    out.writeln('');
    final inclusive = entry.priceMode == PriceMode.inclusive;
    out.writeln(
      _wrap(
        '${entry.regime.label}: prices '
        '${inclusive ? 'include' : 'exclude'} tax',
        width,
      ),
    );
    final summary = entry.taxSummary;
    for (final rate in summary.rates) {
      final slab = summary.byRate[rate]!;
      if (slab.tax == 0 && slab.net == 0) continue;
      out.writeln(
        _row(
          '  ${formatRateBps(rate)} on ${money(slab.net.abs())}',
          money(slab.tax.abs()),
          width,
        ),
      );
      if (entry.regime == TaxRegime.gstIndia) {
        if (entry.interState) {
          out.writeln(_row('    IGST', money(slab.igst.abs()), width));
        } else {
          out.writeln(_row('    CGST', money(slab.cgst.abs()), width));
          out.writeln(_row('    SGST', money(slab.sgst.abs()), width));
        }
      }
    }
    out.writeln(_row('  Taxable value', money(totals.net.abs()), width));
    out.writeln(
      _row('  Total ${entry.regime.label}', money(totals.tax.abs()), width),
    );
  }

  if (entry.payments.isNotEmpty) {
    out.writeln('');
    for (final payment in entry.payments) {
      final label = payment.reference.isEmpty
          ? payment.method.label
          : '${payment.method.label} ${payment.reference}';
      out.writeln(_row(label, money(payment.amount), width));
    }
  }

  if (entry.note.isNotEmpty) {
    out.writeln('');
    out.writeln(_wrap(entry.note, width));
  }
  if (register.receiptFooter.isNotEmpty) {
    out.writeln('');
    out.writeln(_wrap(register.receiptFooter, width));
  }
  return out.toString();
}

String _title(SaleEntry entry) {
  switch (entry.kind) {
    case EntryKind.sale:
      return entry.regime.documentTitle;
    case EntryKind.refund:
      return 'Refund / credit note';
    case EntryKind.cancellation:
      return 'Cancellation';
  }
}

/// `left .......... right` on one line, with the right edge aligned.
///
/// When the two will not fit, the left side is cut rather than wrapped — the
/// money is the part that must survive.
String _row(String left, String right, int width) {
  final room = width - right.length - 1;
  if (room <= 0) return right.padLeft(width);
  final trimmed = left.length > room ? left.substring(0, room) : left;
  return '$trimmed${' ' * (width - trimmed.length - right.length)}$right';
}

List<String> _centred(String text, int width) {
  if (text.trim().isEmpty) return const <String>[];
  return <String>[
    for (final line in _wrap(text, width).split('\n'))
      line.length >= width ? line : ' ' * ((width - line.length) ~/ 2) + line,
  ];
}

/// Breaks [text] on spaces so no line is longer than [width].
String _wrap(String text, int width) {
  final words = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  final lines = <String>[];
  var current = '';
  for (final word in words) {
    if (current.isEmpty) {
      current = word;
    } else if (current.length + 1 + word.length <= width) {
      current = '$current $word';
    } else {
      lines.add(current);
      current = word;
    }
    while (current.length > width) {
      lines.add(current.substring(0, width));
      current = current.substring(width);
    }
  }
  if (current.isNotEmpty) lines.add(current);
  return lines.join('\n');
}

String _stamp(DateTime at) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${at.year}-${two(at.month)}-${two(at.day)} '
      '${two(at.hour)}:${two(at.minute)}';
}

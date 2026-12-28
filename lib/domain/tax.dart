/// Tax arithmetic for a stall receipt.
///
/// Two regimes are supported, plus "none" for a stallholder who is below the
/// registration threshold and must therefore **not** charge tax at all.
///
/// No rate is hard-coded anywhere in this file. The stall sets its own rates;
/// the app only does the arithmetic and labels the result the way the regime
/// expects. Thresholds and published rates change, and a tool that guesses
/// them is worse than a tool that asks.
///
/// Pure Dart.
library;

import 'money.dart';

/// Which tax rules a receipt is printed under.
enum TaxRegime {
  /// India, Goods and Services Tax. Tax on a line is split into CGST + SGST
  /// for a sale inside the stall's own state, or charged as IGST when the
  /// place of supply is another state.
  gstIndia('GST', 'Tax invoice'),

  /// Philippines, value-added tax. One VAT figure on the document. Since
  /// 27 April 2024 the sales document for goods and services is the invoice
  /// (RA 11976, Ease of Paying Taxes Act; RR 7-2024 as amended by RR 11-2024);
  /// an official receipt is only a supplementary proof of payment and does not
  /// support the buyer's input VAT.
  vatPhilippines('VAT', 'Invoice'),

  /// Not registered, or exempt. No tax is charged and no tax is shown.
  none('No tax', 'Sales receipt');

  const TaxRegime(this.label, this.documentTitle);

  /// What the tax is called on the receipt.
  final String label;

  /// The default heading printed at the top of a receipt.
  final String documentTitle;

  static TaxRegime fromName(String? name) {
    for (final r in TaxRegime.values) {
      if (r.name == name) return r;
    }
    return TaxRegime.none;
  }
}

/// Said wherever the app offers the Philippine "Invoice" heading: the slip
/// carries the heading, but only an ATP or a registered CAS/POS makes it a
/// valid invoice, and this app is neither.
const String phNotRegisteredInvoice =
    'This print-out is not a BIR-registered invoice: that needs an Authority '
    'to Print or a registered POS, which this app is not.';

/// The day the GST rate rationalisation took effect (Notification 9/2025-
/// Central Tax (Rate)): the 12% and 28% slabs ended for most goods, and listed
/// handicrafts such as HSN 6912 moved to 5% (Notification 13/2025).
const String gstSlabChangeDate = '22 September 2025';

/// The rates that stopped being general GST slabs on [gstSlabChangeDate]. A
/// few listed goods still carry them, so they are flagged, never refused.
const Set<int> gstEndedSlabsBps = <int>{1200, 2800};

/// A warning for a saved product or default rate that is one of the ended GST
/// slabs, or null. The rate is the stall's own and is left as it is.
String? staleGstRateNote(TaxRegime regime, int rateBps) {
  if (regime != TaxRegime.gstIndia || !gstEndedSlabsBps.contains(rateBps)) {
    return null;
  }
  return '${rateBps ~/ 100}% has not been a general GST slab since '
      '$gstSlabChangeDate. Most goods are now 5% or 18%, listed handicrafts '
      '5%. Check this rate and edit it if it is out of date.';
}

/// Whether the price on the label already has the tax in it.
///
/// Craft stalls almost always price tax-inclusive — the tag says ₹500 and ₹500
/// is what the customer hands over. Tax-exclusive pricing is here for stalls
/// that sell to shops and add the tax on top.
enum PriceMode {
  /// The marked price includes tax; the tax is backed out of it.
  inclusive,

  /// The marked price excludes tax; the tax is added to it.
  exclusive;

  static PriceMode fromName(String? name) =>
      name == 'exclusive' ? PriceMode.exclusive : PriceMode.inclusive;
}

/// One amount of money split the way the receipt has to show it.
///
/// [net] + [tax] == [gross], always, and for an Indian receipt
/// [cgst] + [sgst] + [igst] == [tax], always. Both hold by construction
/// because each part is derived by subtraction from the one above it rather
/// than rounded on its own.
class TaxedAmount {
  const TaxedAmount({
    required this.net,
    required this.tax,
    required this.gross,
    this.cgst = 0,
    this.sgst = 0,
    this.igst = 0,
  });

  /// Nothing — the identity for [plus].
  static const TaxedAmount zero = TaxedAmount(net: 0, tax: 0, gross: 0);

  /// Taxable value, in minor units.
  final int net;

  /// Total tax, in minor units.
  final int tax;

  /// What the customer pays, in minor units.
  final int gross;

  /// Central GST (India, intra-state sale only).
  final int cgst;

  /// State GST (India, intra-state sale only).
  final int sgst;

  /// Integrated GST (India, inter-state sale only).
  final int igst;

  /// Adds two splits component by component.
  ///
  /// Totals on a receipt are the sum of the lines printed above them, never a
  /// fresh percentage of the subtotal, so what is printed always adds up.
  TaxedAmount plus(TaxedAmount other) => TaxedAmount(
    net: net + other.net,
    tax: tax + other.tax,
    gross: gross + other.gross,
    cgst: cgst + other.cgst,
    sgst: sgst + other.sgst,
    igst: igst + other.igst,
  );

  /// The same split with every component negated, for a refund line.
  TaxedAmount get negated => TaxedAmount(
    net: -net,
    tax: -tax,
    gross: -gross,
    cgst: -cgst,
    sgst: -sgst,
    igst: -igst,
  );

  @override
  String toString() =>
      'TaxedAmount(net: $net, tax: $tax, gross: $gross, '
      'cgst: $cgst, sgst: $sgst, igst: $igst)';
}

/// Splits [amount] into net, tax and gross.
///
/// [amount] is the line's money as the stall typed it: the tax-inclusive price
/// under [PriceMode.inclusive], the taxable value under [PriceMode.exclusive].
/// Under [TaxRegime.none] the rate is ignored and nothing is taxed.
///
/// The tax is computed **once per line** on the line's whole amount, not per
/// unit and multiplied — a unit tax rounded and then multiplied by the
/// quantity can be a rupee adrift on a dozen items, and the receipt would not
/// add up to the price on the tag.
TaxedAmount splitTax({
  required int amount,
  required int rateBps,
  required PriceMode mode,
  required TaxRegime regime,
  bool interState = false,
}) {
  if (regime == TaxRegime.none || rateBps <= 0) {
    return TaxedAmount(net: amount, tax: 0, gross: amount);
  }

  final int net;
  final int gross;
  switch (mode) {
    case PriceMode.inclusive:
      gross = amount;
      net = mulDivRound(gross, bpsPerWhole, bpsPerWhole + rateBps);
    case PriceMode.exclusive:
      net = amount;
      gross = net + mulDivRound(net, rateBps, bpsPerWhole);
  }
  final tax = gross - net;

  switch (regime) {
    case TaxRegime.gstIndia:
      if (interState) {
        return TaxedAmount(net: net, tax: tax, gross: gross, igst: tax);
      }
      // Half each way. The second half is the remainder, so an odd number of
      // paise lands on SGST rather than vanishing.
      final cgst = tax ~/ 2;
      return TaxedAmount(
        net: net,
        tax: tax,
        gross: gross,
        cgst: cgst,
        sgst: tax - cgst,
      );
    case TaxRegime.vatPhilippines:
      return TaxedAmount(net: net, tax: tax, gross: gross);
    case TaxRegime.none:
      return TaxedAmount(net: amount, tax: 0, gross: amount);
  }
}

/// A receipt's tax shown the way both regimes require it: one row per rate.
///
/// GST invoices list the taxable value and tax against each rate slab; a VAT
/// receipt separates vatable sales from zero-rated and exempt ones. Keying the
/// rows by rate covers both without the app having to know any rate.
class TaxSummary {
  const TaxSummary(this.byRate);

  /// Builds a summary from already-split line amounts.
  factory TaxSummary.of(Iterable<MapEntry<int, TaxedAmount>> lines) {
    final map = <int, TaxedAmount>{};
    for (final line in lines) {
      map[line.key] = (map[line.key] ?? TaxedAmount.zero).plus(line.value);
    }
    return TaxSummary(Map<int, TaxedAmount>.unmodifiable(map));
  }

  /// Rate in basis points → the totals charged at that rate.
  final Map<int, TaxedAmount> byRate;

  /// Rates present on this receipt, lowest first.
  List<int> get rates => byRate.keys.toList()..sort();

  /// Every rate's totals added together.
  TaxedAmount get total =>
      byRate.values.fold(TaxedAmount.zero, (a, b) => a.plus(b));

  bool get isEmpty => byRate.isEmpty;
}

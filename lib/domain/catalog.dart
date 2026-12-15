/// What the stall has brought to sell.
///
/// A mela catalogue is small — twenty or thirty lines, written out the night
/// before the fair — so it lives in the register document next to the sales
/// rather than in a database of its own.
///
/// Pure Dart.
library;

import 'money.dart';
import 'stored.dart';

/// One thing the stall sells.
///
/// [openingStock] is what was loaded into the van, not a live count: how many
/// are left is worked out from the sales journal, so the number on screen can
/// always be traced back to receipts.
class Product {
  const Product({
    required this.id,
    required this.name,
    required this.unitPrice,
    this.taxRateBps = 0,
    this.hsn = '',
    this.unitLabel = 'pc',
    this.openingStock = 0,
    this.archived = false,
  });

  factory Product.fromJson(Map<String, Object?> json) => Product(
    id: readString(json['id']),
    name: readString(json['name']),
    unitPrice: readInt(json['unitPrice']),
    taxRateBps: readInt(json['taxRateBps']),
    hsn: readString(json['hsn']),
    unitLabel: readString(json['unitLabel'], 'pc'),
    openingStock: readInt(json['openingStock']),
    archived: readBool(json['archived']),
  );

  /// Unique inside one stall's register.
  final String id;

  /// What it is called on the price tag and the receipt.
  final String name;

  /// Price of one unit, in minor units. Tax-inclusive or not according to the
  /// register's [PriceMode].
  final int unitPrice;

  /// Tax rate for this product in basis points (500 = 5%). The stall enters
  /// it; the app never assumes one.
  final int taxRateBps;

  /// HSN or SAC code for an Indian tax invoice, or the PSIC/product code a
  /// Philippine stall wants printed. Free text — it is copied onto the
  /// receipt and never interpreted.
  final String hsn;

  /// `pc`, `kg`, `pack`, `set` — printed next to the quantity.
  final String unitLabel;

  /// How many were brought to the fair.
  final int openingStock;

  /// Hidden from the till. Past sales of it still count; craft stock is often
  /// one-of-a-kind and a sold-out line should leave the grid, not the record.
  final bool archived;

  Product copyWith({
    String? name,
    int? unitPrice,
    int? taxRateBps,
    String? hsn,
    String? unitLabel,
    int? openingStock,
    bool? archived,
  }) => Product(
    id: id,
    name: name ?? this.name,
    unitPrice: unitPrice ?? this.unitPrice,
    taxRateBps: taxRateBps ?? this.taxRateBps,
    hsn: hsn ?? this.hsn,
    unitLabel: unitLabel ?? this.unitLabel,
    openingStock: openingStock ?? this.openingStock,
    archived: archived ?? this.archived,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'name': name,
    'unitPrice': unitPrice,
    'taxRateBps': taxRateBps,
    'hsn': hsn,
    'unitLabel': unitLabel,
    'openingStock': openingStock,
    'archived': archived,
  };

  /// Whether this product can be put on a receipt at all.
  bool get isUsable =>
      id.isNotEmpty &&
      name.trim().isNotEmpty &&
      unitPrice > 0 &&
      unitPrice <= maxAmountMinor &&
      taxRateBps >= 0 &&
      taxRateBps <= bpsPerWhole;

  @override
  String toString() => 'Product($id, $name, $unitPrice)';
}

/// How one product stands at this fair: brought, sold, left.
///
/// [sold] is net of refunds and ignores voided receipts entirely.
class StockLine {
  const StockLine({
    required this.product,
    required this.sold,
    required this.grossTakings,
  });

  final Product product;

  /// Units gone, net of refunds.
  final int sold;

  /// What those units brought in, in minor units, net of refunds.
  final int grossTakings;

  /// Units that should still be on the table.
  int get remaining => product.openingStock - sold;

  /// True when the journal says more went out than was ever brought in —
  /// usually a mid-fair restock that was never written down. The app shows it
  /// rather than clamping it to zero, because a silently clamped count is how
  /// a stall loses track.
  bool get oversold => remaining < 0;
}

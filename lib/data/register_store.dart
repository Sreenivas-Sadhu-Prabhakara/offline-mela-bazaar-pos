import 'package:flutter/foundation.dart';

import '../domain/cart.dart';
import '../domain/catalog.dart';
import '../domain/money.dart';
import '../domain/register.dart';
import '../domain/sale.dart';
import '../domain/tally.dart';
import '../domain/tax.dart';
import 'register_repository.dart';

/// Holds the one register the till is showing and writes every change straight
/// to the phone.
///
/// All the arithmetic and every rule about what may enter the journal live in
/// [Register]; this class only decides *when* to save, where new ids come
/// from, and what the counter currently holds.
class RegisterStore extends ChangeNotifier {
  RegisterStore(this._repository) {
    final loaded = _repository.load();
    _register = loaded.register ?? Register.empty;
    _loadError = loaded.error;
  }

  final RegisterRepository _repository;

  late Register _register;
  Register get register => _register;

  Cart _cart = Cart.empty;
  Cart get cart => _cart;

  Tender _tender = Tender.empty;
  Tender get tender => _tender;

  /// Set when the stored register could not be read. While this is set the
  /// till refuses to write, so a corrupt document is never overwritten with a
  /// fresh one.
  String? _loadError;
  String? get loadError => _loadError;

  /// Set when the last write could not be stored, so the UI can say so instead
  /// of pretending the receipt is safe.
  String? _saveError;
  String? get saveError => _saveError;

  /// Whether this phone will keep anything at all.
  bool get isPersistent => _repository.isPersistent;

  int _sequence = 0;

  /// Ids only have to be unique inside one phone's register, so the clock plus
  /// a counter is enough and keeps the app free of another dependency.
  String _newId(String prefix) {
    _sequence++;
    final stamp = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    return '$prefix-$stamp-$_sequence';
  }

  Future<void> _commit(Register next) async {
    _register = next;
    notifyListeners();
    final ok = await _repository.save(next);
    final error = ok ? null : 'This phone would not store the last change.';
    if (error != _saveError) {
      _saveError = error;
      notifyListeners();
    }
  }

  // ------------------------------------------------------------------- cart

  void addToCart(Product product, {int delta = 1}) {
    _cart = _cart.change(_register.cartLine(product, 1), delta);
    notifyListeners();
  }

  void removeFromCart(String productId) {
    _cart = _cart.withoutProduct(productId);
    notifyListeners();
  }

  void clearCart() {
    _cart = Cart.empty;
    _tender = Tender.empty;
    notifyListeners();
  }

  void setTender(PayMethod method, int amount, {String? reference}) {
    _tender = _tender.withMethod(method, amount, reference: reference);
    notifyListeners();
  }

  void resetTender() {
    _tender = Tender.empty;
    notifyListeners();
  }

  /// What the counter comes to under the register's current rules.
  int get cartGross =>
      _cart.totalFor(_register.priceMode, _register.regime).gross;

  // ---------------------------------------------------------------- selling

  /// Rings up whatever is on the counter. Returns the new receipt, or the
  /// reason it was refused.
  ///
  /// Clears the counter only on success, so a refused sale is still there to
  /// be fixed.
  Future<({SaleEntry? entry, String? error})> checkout({
    bool interState = false,
    String customerName = '',
    String customerTaxId = '',
  }) async {
    final blocked = _writeBlock();
    if (blocked != null) return (entry: null, error: blocked);
    final result = _register.ringUp(
      id: _newId('r'),
      at: DateTime.now(),
      lines: _cart.lines,
      payments: _tender.toPayments(),
      interState: interState,
      customerName: customerName,
      customerTaxId: customerTaxId,
    );
    if (!result.ok) return (entry: null, error: result.error);
    _cart = Cart.empty;
    _tender = Tender.empty;
    await _commit(result.register!);
    return (entry: result.entry, error: null);
  }

  Future<({SaleEntry? entry, String? error})> refund({
    required String saleId,
    required Map<String, int> qtyByProduct,
    required PayMethod method,
    String note = '',
  }) async {
    final blocked = _writeBlock();
    if (blocked != null) return (entry: null, error: blocked);

    // The money handed back is priced from the original receipt, never typed
    // in a second time, so the refund and its tender cannot disagree.
    final result = _register.refundSale(
      id: _newId('r'),
      at: DateTime.now(),
      saleId: saleId,
      qtyByProduct: qtyByProduct,
      payments: <Payment>[
        Payment(
          method: method,
          amount: _register.refundGross(saleId, qtyByProduct),
        ),
      ],
      note: note,
    );
    if (!result.ok) return (entry: null, error: result.error);
    await _commit(result.register!);
    return (entry: result.entry, error: null);
  }

  Future<({SaleEntry? entry, String? error})> cancelSale(
    String saleId, {
    String note = '',
  }) async {
    final blocked = _writeBlock();
    if (blocked != null) return (entry: null, error: blocked);
    final result = _register.cancelSale(
      id: _newId('r'),
      at: DateTime.now(),
      saleId: saleId,
      note: note,
    );
    if (!result.ok) return (entry: null, error: result.error);
    await _commit(result.register!);
    return (entry: result.entry, error: null);
  }

  // ------------------------------------------------------------------- days

  Future<String?> openDay({required String label, int openingFloat = 0}) async {
    final blocked = _writeBlock();
    if (blocked != null) return blocked;
    final next = _register.openDay(
      id: _newId('d'),
      label: label,
      at: DateTime.now(),
      openingFloat: openingFloat,
    );
    if (next == null) return 'A day is already open.';
    await _commit(next);
    return null;
  }

  Future<String?> closeDay({
    Map<PayMethod, int> counted = const <PayMethod, int>{},
    String note = '',
  }) async {
    final blocked = _writeBlock();
    if (blocked != null) return blocked;
    final next = _register.closeDay(
      at: DateTime.now(),
      counted: counted,
      note: note,
    );
    if (next == null) return 'No day is open.';
    _cart = Cart.empty;
    _tender = Tender.empty;
    await _commit(next);
    return null;
  }

  // -------------------------------------------------------------- catalogue

  /// Adds or replaces a catalogue line. Pass [id] to edit an existing one.
  Future<String?> saveProduct({
    String? id,
    required String name,
    required int unitPrice,
    int taxRateBps = 0,
    String hsn = '',
    String unitLabel = 'pc',
    int openingStock = 0,
  }) async {
    final blocked = _writeBlock();
    if (blocked != null) return blocked;
    final product = Product(
      id: id ?? _newId('p'),
      name: name.trim(),
      unitPrice: unitPrice,
      taxRateBps: taxRateBps,
      hsn: hsn.trim(),
      unitLabel: unitLabel.trim().isEmpty ? 'pc' : unitLabel.trim(),
      openingStock: openingStock,
      archived: id == null
          ? false
          : _register.productById(id)?.archived ?? false,
    );
    if (!product.isUsable) return 'A name and a price above zero are needed.';
    await _commit(_register.withProduct(product));
    return null;
  }

  Future<void> setArchived(String productId, bool archived) async {
    final product = _register.productById(productId);
    if (product == null) return;
    await _commit(_register.withProduct(product.copyWith(archived: archived)));
  }

  /// Removes a catalogue line. Refused once it has been sold, because a
  /// receipt may not point at a product that no longer exists.
  Future<String?> deleteProduct(String productId) async {
    final blocked = _writeBlock();
    if (blocked != null) return blocked;
    if (_register.grossSoldQty(productId) != 0) {
      return 'It has been sold at this fair. Hide it instead.';
    }
    await _commit(_register.withoutProduct(productId));
    return null;
  }

  // --------------------------------------------------------------- settings

  Future<void> updateSettings({
    String? stallName,
    String? stallCode,
    String? taxId,
    String? address,
    Currency? currency,
    TaxRegime? regime,
    PriceMode? priceMode,
    int? defaultTaxRateBps,
    String? receiptFooter,
  }) => _commit(
    _register.copyWith(
      stallName: stallName?.trim(),
      stallCode: stallCode?.trim().isEmpty ?? true
          ? null
          : stallCode!.trim().toUpperCase(),
      taxId: taxId?.trim(),
      address: address?.trim(),
      currency: currency,
      regime: regime,
      priceMode: priceMode,
      defaultTaxRateBps: defaultTaxRateBps,
      receiptFooter: receiptFooter?.trim(),
    ),
  );

  /// The raw stored JSON, for the stallholder's own backup.
  String? rawDocument() => _repository.rawDocument();

  /// Empties the register on this phone. There is no copy anywhere else, so
  /// the caller must confirm first.
  Future<void> deleteEverything() async {
    await _repository.clear();
    _register = Register.empty;
    _cart = Cart.empty;
    _tender = Tender.empty;
    _loadError = null;
    _saveError = null;
    notifyListeners();
  }

  /// The day-close figures for the day that is trading now.
  DayTally? get currentTally {
    final session = _register.currentSession;
    return session == null ? null : _register.tallyFor(session);
  }

  /// Why a write is not allowed right now, or null.
  String? _writeBlock() => _loadError == null
      ? null
      : 'The stored register could not be read, so nothing new can be written '
            'on top of it. Copy your data out from Settings first.';
}

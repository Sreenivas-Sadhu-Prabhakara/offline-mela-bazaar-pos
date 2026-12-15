import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/register.dart';

/// Reads and writes the whole register to the phone's own storage.
///
/// One JSON document under one key. A fair is a few hundred receipts at most,
/// so there is nothing to gain from a database engine and a lot to gain from a
/// record a person could read with their own eyes.
///
/// There is no server and no sync. Nothing in this class opens a socket.
class RegisterRepository {
  RegisterRepository(SharedPreferences prefs) : _prefs = prefs;

  /// For a phone that would not hand over its storage at all. The till still
  /// runs and still adds up; it just cannot keep anything, and says so.
  RegisterRepository.unavailable() : _prefs = null;

  /// The storage key. Versioned, so a future format change can migrate
  /// instead of guessing.
  static const String storageKey = 'melapos.register.v1';

  final SharedPreferences? _prefs;

  /// Whether this phone gave the app somewhere to keep the register.
  bool get isPersistent => _prefs != null;

  /// Opens the stored register. A missing or empty document comes back as a
  /// fresh register.
  ///
  /// A document that will not parse is **not** silently replaced: it is
  /// returned as a failure so the app can refuse to trade on top of a record
  /// it cannot read. Overwriting a day's takings with an empty till would be
  /// the worst thing this app could do.
  ({Register? register, String? error}) load() {
    final raw = _prefs?.getString(storageKey);
    if (raw == null || raw.isEmpty) {
      return (register: Register.empty, error: null);
    }
    try {
      return (register: Register.fromJson(jsonDecode(raw)), error: null);
    } on FormatException catch (e) {
      return (
        register: null,
        error: 'The register on this phone could not be read ($e).',
      );
    }
  }

  /// Writes the register. Returns false if the platform refused to store it.
  Future<bool> save(Register register) async {
    final prefs = _prefs;
    if (prefs == null) return false;
    return prefs.setString(storageKey, jsonEncode(register.toJson()));
  }

  /// The raw stored document, for the "copy my data out" button in settings.
  String? rawDocument() => _prefs?.getString(storageKey);

  /// Forgets everything. Used by "delete all data" in settings.
  Future<bool> clear() async => await _prefs?.remove(storageKey) ?? true;
}

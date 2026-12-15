/// Reading a stored document without trusting it.
///
/// The register is kept as JSON on the phone. A half-written file, a document
/// from an older version, or a hand-edited backup can all put the wrong type
/// in a field — and a cast that throws at the moment a stallholder opens the
/// till is worse than a field that falls back to a sane default.
///
/// Every `fromJson` in `lib/domain/` reads through these, so none of them can
/// throw on bad input. What cannot be read keeps its default and the rest of
/// the register still opens.
///
/// Pure Dart.
library;

String readString(Object? value, [String fallback = '']) =>
    value is String ? value : fallback;

int readInt(Object? value, [int fallback = 0]) =>
    value is num ? value.toInt() : fallback;

bool readBool(Object? value, [bool fallback = false]) =>
    value is bool ? value : fallback;

List<Object?> readList(Object? value) =>
    value is List<Object?> ? value : const <Object?>[];

Map<String, Object?> readMap(Object? value) =>
    value is Map<String, Object?> ? value : const <String, Object?>{};

/// The maps inside a list, skipping anything that is not one.
Iterable<Map<String, Object?>> readMaps(Object? value) sync* {
  for (final item in readList(value)) {
    if (item is Map<String, Object?>) yield item;
  }
}

DateTime readTime(Object? value, DateTime fallback) =>
    readTimeOrNull(value) ?? fallback;

DateTime? readTimeOrNull(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;

/// The epoch, used when a stored timestamp cannot be read at all. A receipt
/// dated 1970 is obviously wrong to anyone looking at it, which is the point:
/// it does not pretend to be today.
final DateTime unknownTime = DateTime.fromMillisecondsSinceEpoch(0);

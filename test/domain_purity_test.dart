import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mela_pos/domain/register.dart';

/// `lib/domain/` holds every rule about money, tax and the journal, and must
/// stay runnable without a device. These tests fail the build if a Flutter or
/// platform import creeps into it, and if anything anywhere in the app ever
/// reaches for the network.
void main() {
  final domain = Directory('lib/domain');

  test('the domain directory exists and holds the rules', () {
    expect(domain.existsSync(), isTrue);
    final files = domain
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    expect(files.length, greaterThanOrEqualTo(8));
  });

  test('no file in lib/domain imports Flutter or anything platform-bound', () {
    const banned = <String>[
      'package:flutter/',
      'package:flutter_test/',
      'dart:ui',
      'dart:io',
      'package:shared_preferences/',
      'package:share_plus/',
    ];

    final offences = <String>[];
    for (final file in domain.listSync().whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      for (final line in file.readAsStringSync().split('\n')) {
        final trimmed = line.trim();
        if (!trimmed.startsWith('import ') && !trimmed.startsWith('export ')) {
          continue;
        }
        for (final needle in banned) {
          if (trimmed.contains(needle)) {
            offences.add('${file.path}: $trimmed');
          }
        }
      }
    }

    expect(offences, isEmpty);
  });

  test('no file anywhere in lib makes a network call', () {
    // Offline is the whole point of this app: a stall at a mela has no signal
    // and the register must never depend on one. There is no backend to talk
    // to even if something tried.
    const banned = <String>[
      'package:http/',
      'dart:html',
      'HttpClient',
      'Socket.connect',
      'WebSocket',
      'NetworkImage',
      'Uri.https',
      'Uri.http(',
    ];

    final offences = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final source = entity.readAsStringSync();
      for (final needle in banned) {
        if (source.contains(needle)) offences.add('${entity.path}: $needle');
      }
    }

    expect(offences, isEmpty);
  });

  test('no font or asset is fetched from outside the app', () {
    // A font pulled from a CDN would make the app wait on a network it does
    // not have. The app uses whatever typeface the phone already carries.
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec.contains('google_fonts'), isFalse);
    expect(pubspec.contains('fonts.googleapis.com'), isFalse);
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      expect(
        entity.readAsStringSync().contains('http'),
        isFalse,
        reason: '${entity.path} mentions a URL scheme',
      );
    }
  });

  test('the domain is usable with nothing but Dart', () {
    // If this compiles and runs in a plain test, the rules are portable: the
    // same arithmetic could be checked by a spreadsheet or re-used in another
    // front end.
    const register = Register();
    expect(register.nextSeq, 1);
    expect(register.receiptNumber(1), 'S1-0001');
    expect(register.currentSession, isNull);
  });
}

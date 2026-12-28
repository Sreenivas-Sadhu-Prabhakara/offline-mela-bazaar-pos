import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mela_pos/data/register_repository.dart';
import 'package:mela_pos/data/register_store.dart';
import 'package:mela_pos/domain/sale.dart';
import 'package:mela_pos/domain/tax.dart';
import 'package:mela_pos/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Drives the app the way a stallholder would: open the day, add a line to the
/// catalogue, sell one, take the cash, and see the receipt.
Future<RegisterStore> _pumpApp(WidgetTester tester) async {
  // A phone-shaped surface: the default 800x600 test window is nothing like
  // the tall screen the till is actually used on.
  tester.view.physicalSize = const Size(1080, 2160);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues(<String, Object>{});
  final store = RegisterStore(
    RegisterRepository(await SharedPreferences.getInstance()),
  );
  await tester.pumpWidget(MelaPosApp(store: store));
  await tester.pumpAndSettle();
  return store;
}

/// Scrolls a widget into view before tapping it, the way a thumb would.
Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _openDay(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(FilledButton, 'Open the day'));
  await tester.pumpAndSettle();
  // "Which day is this?" comes pre-filled with "Day 1".
  await tester.tap(find.widgetWithText(FilledButton, 'OK'));
  await tester.pumpAndSettle();
  // The change float.
  await tester.enterText(find.byType(TextFormField), '500');
  await tester.tap(find.widgetWithText(FilledButton, 'OK'));
  await tester.pumpAndSettle();
}

Future<void> _addProduct(
  WidgetTester tester, {
  required String name,
  required String price,
}) async {
  await tester.tap(find.text('Add what you are selling'));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(FloatingActionButton, 'Add'));
  await tester.pumpAndSettle();
  final fields = find.byType(TextFormField);
  await tester.enterText(fields.at(0), name);
  await tester.enterText(fields.at(1), price);
  await tester.tap(find.widgetWithText(FilledButton, 'Save'));
  await tester.pumpAndSettle();
  await tester.pageBack();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a product saved at 12% GST is flagged, and keeps its rate', (
    tester,
  ) async {
    final store = await _pumpApp(tester);
    await store.updateSettings(
      regime: TaxRegime.gstIndia,
      defaultTaxRateBps: 1200,
    );
    await tester.pumpAndSettle();
    await _openDay(tester);
    await tester.tap(find.text('Add what you are selling'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FloatingActionButton, 'Add'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Vase');
    await tester.enterText(fields.at(1), '450');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(store.register.products.single.taxRateBps, 1200);
    expect(find.textContaining('since 22 September 2025'), findsOneWidget);
  });

  testWidgets('a Philippine VAT stall is told the slip is not a registered '
      'invoice, and a non-VAT one that it still owes invoices', (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Which rules you trade under'));
    expect(find.textContaining('under RA 11976 the invoice'), findsOneWidget);
    expect(find.textContaining('not a BIR-registered invoice'), findsOneWidget);
    expect(
      find.textContaining('VAT or not, must still issue registered invoices'),
      findsOneWidget,
    );
    await tester.tap(find.text('VAT').last);
    await tester.pumpAndSettle();
    // The choice is made once; the Tax section keeps saying it afterwards.
    expect(find.textContaining('not a BIR-registered invoice'), findsOneWidget);
  });

  testWidgets('a stall opens, sells one thing and gets a receipt', (
    tester,
  ) async {
    final store = await _pumpApp(tester);

    expect(find.text('Open the day'), findsWidgets);
    await _openDay(tester);
    expect(store.register.currentSession, isNotNull);
    expect(store.register.currentSession!.openingFloat, 50000);

    await _addProduct(tester, name: 'Terracotta pot', price: '300');
    expect(store.register.products.single.unitPrice, 30000);
    expect(find.text('Terracotta pot'), findsWidgets);

    // Two taps on the tile put two on the counter.
    await tester.tap(find.text('Terracotta pot').first);
    await tester.pump();
    await tester.tap(find.text('Terracotta pot').first);
    await tester.pumpAndSettle();
    expect(store.cart.itemCount, 2);
    expect(find.textContaining('Take ₹600'), findsOneWidget);

    await tester.tap(find.textContaining('Take ₹600'));
    await tester.pumpAndSettle();
    // The whole bill is pre-tendered as cash, so one tap ends the sale.
    expect(store.tender.amounts[PayMethod.cash], 60000);
    await tester.tap(find.text('Done — print receipt'));
    await tester.pumpAndSettle();

    expect(store.register.entries.length, 1);
    final entry = store.register.entries.single;
    expect(entry.grossAbs, 60000);
    expect(entry.isBalanced, isTrue);
    expect(store.cart.isEmpty, isTrue);
    expect(find.textContaining('S1-0001'), findsWidgets);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
  });

  testWidgets('the day closes against a counted cash box', (tester) async {
    final store = await _pumpApp(tester);
    await _openDay(tester);
    await _addProduct(tester, name: 'Terracotta pot', price: '300');

    await tester.tap(find.text('Terracotta pot').first);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Take ₹300'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done — print receipt'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    await _tap(tester, find.text('Close day'));
    expect(find.textContaining('Close Day 1'), findsOneWidget);
    // Expected is the ₹500 float plus the ₹300 taken.
    expect(find.textContaining('expected ₹800'), findsOneWidget);

    await _tap(tester, find.widgetWithText(OutlinedButton, 'Count'));
    await tester.enterText(find.byType(TextFormField), '750');
    await _tap(tester, find.widgetWithText(FilledButton, 'OK'));
    expect(find.textContaining('short ₹50'), findsOneWidget);

    await _tap(tester, find.text('Close the day'));
    await _tap(tester, find.widgetWithText(FilledButton, 'Close'));

    final session = store.register.sessions.single;
    expect(session.isOpen, isFalse);
    expect(session.counted[PayMethod.cash], 75000);
    final tally = store.register.tallyFor(session);
    expect(tally.netVariance, -5000);
  });

  testWidgets('a phone with no storage still trades, and says so', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2160);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final store = RegisterStore(RegisterRepository.unavailable());
    await tester.pumpWidget(MelaPosApp(store: store));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('would not give the app storage'),
      findsOneWidget,
    );
    expect(find.text('Open the day'), findsWidgets);
  });
}

import 'package:flutter/material.dart';

import 'app_scope.dart';
import 'sales_view.dart';
import 'settings_view.dart';
import 'stock_view.dart';
import 'till_view.dart';

/// The shell: four places to be, and a warning strip when the phone cannot
/// keep what the till is writing.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;

  static const List<String> _titles = <String>[
    'Till',
    'Receipts',
    'Stock',
    'Settings',
  ];

  @override
  Widget build(BuildContext context) {
    final store = RegisterScope.of(context);
    final stall = store.register.stallName;

    return Scaffold(
      appBar: AppBar(
        title: Text(_tab == 0 && stall.isNotEmpty ? stall : _titles[_tab]),
      ),
      body: Column(
        children: <Widget>[
          if (store.loadError != null)
            _Strip(message: store.loadError!, severe: true),
          if (store.loadError == null && !store.isPersistent)
            const _Strip(
              message:
                  'This phone would not give the app storage. The till works, '
                  'but nothing will be kept when you close it.',
              severe: true,
            ),
          if (store.saveError != null)
            _Strip(message: store.saveError!, severe: true),
          Expanded(
            child: switch (_tab) {
              0 => const TillView(),
              1 => const SalesView(),
              2 => const StockView(),
              _ => const SettingsView(),
            },
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (index) => setState(() => _tab = index),
        destinations: const <Widget>[
          NavigationDestination(
            icon: Icon(Icons.point_of_sale_outlined),
            selectedIcon: Icon(Icons.point_of_sale),
            label: 'Till',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: 'Receipts',
          ),
          NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            selectedIcon: Icon(Icons.inventory_2),
            label: 'Stock',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}

class _Strip extends StatelessWidget {
  const _Strip({required this.message, this.severe = false});

  final String message;
  final bool severe;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      color: severe ? scheme.errorContainer : scheme.secondaryContainer,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Text(
        message,
        style: TextStyle(
          color: severe ? scheme.onErrorContainer : scheme.onSecondaryContainer,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../domain/money.dart';
import 'app_scope.dart';
import 'catalog_screen.dart';
import 'theme.dart';

/// What was brought, what has gone, what is left — per stall, for the whole
/// fair.
///
/// Every number here is derived from the receipts, so it can be traced back to
/// them. Nothing on this screen is typed in except the "brought" figure in the
/// catalogue.
class StockView extends StatelessWidget {
  const StockView({super.key});

  @override
  Widget build(BuildContext context) {
    final store = RegisterScope.of(context);
    final register = store.register;
    final lines = register.stockLines();
    final currency = register.currency;
    final scheme = Theme.of(context).colorScheme;

    if (lines.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.inventory_2_outlined, size: 56),
              const SizedBox(height: 14),
              Text(
                'Nothing in the catalogue',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Add what you are selling'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const CatalogScreen(),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final total = register.taxSummary.total;
    return ListView(
      children: <Widget>[
        Container(
          color: scheme.surfaceContainerHigh,
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '${formatMoney(total.gross, currency)} taken over '
                '${register.sessions.length} '
                '${register.sessions.length == 1 ? 'day' : 'days'}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (total.tax != 0)
                Text(
                  '${formatMoney(total.net, currency)} taxable · '
                  '${formatMoney(total.tax, currency)} ${register.regime.label}',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
            ],
          ),
        ),
        for (final line in lines)
          ListTile(
            title: Text(
              line.product.name,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              <String>[
                if (line.product.openingStock > 0)
                  'brought ${line.product.openingStock}',
                'sold ${line.sold}',
                if (line.product.openingStock > 0)
                  line.oversold
                      ? 'OVERSOLD by ${-line.remaining}'
                      : '${line.remaining} left',
                if (line.product.archived) 'hidden from the till',
              ].join(' · '),
              style: TextStyle(
                color: line.oversold
                    ? AppTheme.outInk
                    : scheme.onSurfaceVariant,
                fontWeight: line.oversold ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
            trailing: Text(
              formatMoney(line.grossTakings, currency),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: OutlinedButton.icon(
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Edit the catalogue'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const CatalogScreen()),
            ),
          ),
        ),
      ],
    );
  }
}

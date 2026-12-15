import 'package:flutter/material.dart';

import '../domain/catalog.dart';
import '../domain/money.dart';
import '../domain/tally.dart';
import 'app_scope.dart';
import 'catalog_screen.dart';
import 'checkout_sheet.dart';
import 'day_close_sheet.dart';
import 'prompts.dart';
import 'theme.dart';

/// The selling screen: the day, the goods, the counter.
///
/// One tap on a product adds one. The total is always on screen and always
/// adds up to the sum of the lines above it.
class TillView extends StatelessWidget {
  const TillView({super.key});

  @override
  Widget build(BuildContext context) {
    final store = RegisterScope.of(context);
    final register = store.register;
    final session = register.currentSession;

    if (session == null) {
      return _OpenDayPanel(
        dayNumber: register.sessions.length + 1,
        hasHistory: register.sessions.isNotEmpty,
      );
    }

    final products = register.sellableProducts;
    return Column(
      children: <Widget>[
        const _DayBanner(),
        Expanded(
          child: products.isEmpty
              ? const _EmptyCatalogue()
              : _ProductGrid(products: products),
        ),
        const _CounterPanel(),
      ],
    );
  }
}

class _OpenDayPanel extends StatelessWidget {
  const _OpenDayPanel({required this.dayNumber, required this.hasHistory});

  final int dayNumber;
  final bool hasHistory;

  @override
  Widget build(BuildContext context) {
    final store = RegisterScope.read(context);
    final currency = store.register.currency;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Icon(
              Icons.storefront_outlined,
              size: 64,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              hasHistory ? 'Open the next day' : 'Open the day',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'Sales belong to a trading day so the cash box can be counted '
              'against them at the end of it.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              icon: const Icon(Icons.play_arrow),
              label: const Text('Open the day'),
              onPressed: () async {
                final label = await askText(
                  context,
                  title: 'Which day is this?',
                  initial: 'Day $dayNumber',
                  hint: 'Day 1, Saturday, Surajkund…',
                );
                if (label == null || !context.mounted) return;
                final float = await askMoney(
                  context,
                  title: 'Change float in the cash box',
                  currency: currency,
                  helper:
                      'The notes and coins you start with. Counted back in at '
                      'the close, so it is not mistaken for takings.',
                );
                if (float == null || !context.mounted) return;
                final error = await store.openDay(
                  label: label,
                  openingFloat: float,
                );
                if (error != null && context.mounted) {
                  say(context, error, bad: true);
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _DayBanner extends StatelessWidget {
  const _DayBanner();

  @override
  Widget build(BuildContext context) {
    final store = RegisterScope.of(context);
    final tally = store.currentTally;
    if (tally == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final currency = store.register.currency;

    return Material(
      color: scheme.secondaryContainer,
      child: InkWell(
        onTap: () => showDayCloseSheet(context),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      tally.session.label,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: scheme.onSecondaryContainer,
                      ),
                    ),
                    Text(
                      '${countOf(tally.saleCount, 'receipt')} · '
                      '${formatMoney(tally.takings, currency)} taken',
                      style: TextStyle(color: scheme.onSecondaryContainer),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: () => showDayCloseSheet(context),
                child: const Text('Close day'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyCatalogue extends StatelessWidget {
  const _EmptyCatalogue();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.inventory_2_outlined, size: 56),
            const SizedBox(height: 16),
            Text(
              'Nothing to sell yet',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              'Write down what you have brought: a name, a price, and how '
              'many you loaded.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Add what you are selling'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const CatalogScreen()),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProductGrid extends StatelessWidget {
  const _ProductGrid({required this.products});

  final List<Product> products;

  @override
  Widget build(BuildContext context) {
    final store = RegisterScope.of(context);
    final currency = store.register.currency;

    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 210,
        mainAxisExtent: 120,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
      ),
      itemCount: products.length + 1,
      itemBuilder: (context, index) {
        if (index == products.length) {
          return OutlinedButton.icon(
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Catalogue'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const CatalogScreen()),
            ),
          );
        }
        final product = products[index];
        final inCart = store.cart.qtyOf(product.id);
        final left =
            product.openingStock - store.register.netSoldQty(product.id);
        return _ProductTile(
          product: product,
          currency: currency,
          inCart: inCart,
          remaining: product.openingStock == 0 ? null : left,
          onTap: () => store.addToCart(product),
          onLongPress: inCart == 0
              ? null
              : () => store.addToCart(product, delta: -1),
        );
      },
    );
  }
}

class _ProductTile extends StatelessWidget {
  const _ProductTile({
    required this.product,
    required this.currency,
    required this.inCart,
    required this.remaining,
    required this.onTap,
    this.onLongPress,
  });

  final Product product;
  final Currency currency;
  final int inCart;
  final int? remaining;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final soldOut = remaining != null && remaining! <= 0;
    // The InkWell is what announces itself as a button and carries the tap
    // action; wrapping it in another Semantics node would put the label on a
    // node with no action on it, which is unreachable by touch exploration.
    return Material(
      color: inCart > 0 ? scheme.primaryContainer : scheme.surfaceContainerHigh,
      borderRadius: const BorderRadius.all(Radius.circular(14)),
      child: InkWell(
        borderRadius: const BorderRadius.all(Radius.circular(14)),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Text(
                  product.name,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: inCart > 0 ? scheme.onPrimaryContainer : null,
                  ),
                ),
              ),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      formatMoney(product.unitPrice, currency),
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: inCart > 0 ? scheme.onPrimaryContainer : null,
                      ),
                    ),
                  ),
                  if (inCart > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        borderRadius: const BorderRadius.all(
                          Radius.circular(20),
                        ),
                      ),
                      child: Text(
                        '$inCart',
                        semanticsLabel: '$inCart on the counter',
                        style: TextStyle(
                          color: scheme.onPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
              if (remaining != null)
                Text(
                  soldOut ? 'none left' : '$remaining left',
                  style: TextStyle(
                    fontSize: 13,
                    color: soldOut ? AppTheme.outInk : scheme.onSurfaceVariant,
                    fontWeight: soldOut ? FontWeight.w700 : FontWeight.w400,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CounterPanel extends StatelessWidget {
  const _CounterPanel();

  @override
  Widget build(BuildContext context) {
    final store = RegisterScope.of(context);
    final cart = store.cart;
    final currency = store.register.currency;
    final scheme = Theme.of(context).colorScheme;
    if (cart.isEmpty) return const SizedBox(height: 8);

    return Material(
      elevation: 8,
      color: scheme.surfaceContainerHighest,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 190),
                child: ListView(
                  shrinkWrap: true,
                  children: <Widget>[
                    for (final line in cart.lines)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          children: <Widget>[
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'One fewer ${line.name}',
                              icon: const Icon(Icons.remove_circle_outline),
                              onPressed: () => store.addToCart(
                                store.register.productById(line.productId)!,
                                delta: -1,
                              ),
                            ),
                            Text(
                              '${line.qty}',
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                line.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 16),
                              ),
                            ),
                            Text(
                              formatMoney(line.amount, currency),
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const Divider(height: 12),
              Row(
                children: <Widget>[
                  TextButton(
                    onPressed: () async {
                      final yes = await confirm(
                        context,
                        title: 'Clear the counter?',
                        message:
                            'Nothing has been rung up yet, so nothing is lost '
                            'from the register.',
                        confirmLabel: 'Clear',
                      );
                      if (yes) store.clearCart();
                    },
                    child: const Text('Clear'),
                  ),
                  const Spacer(),
                  Text(
                    '${cart.itemCount} items',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
              SizedBox(
                height: AppTheme.payButtonHeight,
                child: FilledButton(
                  onPressed: () => showCheckoutSheet(context),
                  child: Text(
                    'Take ${formatMoney(store.cartGross, currency)}',
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../domain/catalog.dart';
import '../domain/money.dart';
import '../domain/tax.dart';
import 'app_scope.dart';
import 'prompts.dart';

/// What the stall has brought: a name, a price, a tax rate, and how many were
/// loaded into the van.
class CatalogScreen extends StatelessWidget {
  const CatalogScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = RegisterScope.of(context);
    final register = store.register;
    final currency = register.currency;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Catalogue')),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('Add'),
        onPressed: () => _edit(context, null),
      ),
      body: register.products.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Add a line for everything you are selling. One tap on the '
                  'till puts one on the counter.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 88),
              children: <Widget>[
                for (final product in register.products)
                  ListTile(
                    title: Text(
                      product.name,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: product.archived
                            ? scheme.onSurfaceVariant
                            : null,
                      ),
                    ),
                    subtitle: Text(
                      <String>[
                        formatMoney(product.unitPrice, currency),
                        if (register.regime != TaxRegime.none)
                          '${formatRateBps(product.taxRateBps)} '
                              '${register.regime.label}',
                        if (product.hsn.isNotEmpty) 'HSN ${product.hsn}',
                        if (product.openingStock > 0)
                          'brought ${product.openingStock}',
                        if (product.archived) 'hidden',
                        ?staleGstRateNote(register.regime, product.taxRateBps),
                      ].join(' · '),
                    ),
                    trailing: PopupMenuButton<String>(
                      onSelected: (choice) async {
                        switch (choice) {
                          case 'edit':
                            await _edit(context, product);
                          case 'hide':
                            await store.setArchived(
                              product.id,
                              !product.archived,
                            );
                          case 'delete':
                            final yes = await confirm(
                              context,
                              title: 'Remove ${product.name}?',
                              message:
                                  'Only possible while it has never been sold '
                                  'at this fair.',
                              confirmLabel: 'Remove',
                              destructive: true,
                            );
                            if (!yes || !context.mounted) return;
                            final error = await store.deleteProduct(product.id);
                            if (error != null && context.mounted) {
                              say(context, error, bad: true);
                            }
                        }
                      },
                      itemBuilder: (_) => <PopupMenuEntry<String>>[
                        const PopupMenuItem<String>(
                          value: 'edit',
                          child: Text('Edit'),
                        ),
                        PopupMenuItem<String>(
                          value: 'hide',
                          child: Text(
                            product.archived ? 'Show on the till' : 'Hide',
                          ),
                        ),
                        const PopupMenuItem<String>(
                          value: 'delete',
                          child: Text('Remove'),
                        ),
                      ],
                    ),
                    onTap: () => _edit(context, product),
                  ),
              ],
            ),
    );
  }

  Future<void> _edit(BuildContext context, Product? product) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => _ProductSheet(product: product),
      );
}

class _ProductSheet extends StatefulWidget {
  const _ProductSheet({required this.product});

  final Product? product;

  @override
  State<_ProductSheet> createState() => _ProductSheetState();
}

class _ProductSheetState extends State<_ProductSheet> {
  final GlobalKey<FormState> _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _price;
  late final TextEditingController _rate;
  late final TextEditingController _hsn;
  late final TextEditingController _unit;
  late final TextEditingController _stock;

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    final store = RegisterScope.read(context);
    _name = TextEditingController(text: p?.name ?? '');
    _price = TextEditingController(
      text: p == null ? '' : minorToInputString(p.unitPrice),
    );
    _rate = TextEditingController(
      text: formatRateBps(
        p?.taxRateBps ?? store.register.defaultTaxRateBps,
      ).replaceAll('%', ''),
    );
    _hsn = TextEditingController(text: p?.hsn ?? '');
    _unit = TextEditingController(text: p?.unitLabel ?? 'pc');
    _stock = TextEditingController(
      text: p == null || p.openingStock == 0 ? '' : '${p.openingStock}',
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _rate.dispose();
    _hsn.dispose();
    _unit.dispose();
    _stock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = RegisterScope.of(context);
    final register = store.register;
    final taxed = register.regime != TaxRegime.none;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                widget.product == null ? 'New line' : 'Edit line',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _name,
                autofocus: widget.product == null,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Name on the receipt',
                ),
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Give it a name' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _price,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: register.priceMode == PriceMode.inclusive
                      ? 'Price on the tag (tax included)'
                      : 'Price before tax',
                  prefixText: '${register.currency.symbol} ',
                ),
                validator: (v) {
                  final parsed = parseMoney(v ?? '');
                  if (parsed == null) return 'Enter a price';
                  return parsed <= 0 ? 'A price above zero' : null;
                },
              ),
              if (taxed) ...<Widget>[
                const SizedBox(height: 12),
                TextFormField(
                  controller: _rate,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: '${register.regime.label} rate',
                    suffixText: '%',
                    helperMaxLines: 3,
                    helperText:
                        'The rate for this product. Check current rules — '
                        'rates and slabs change, and this app never assumes '
                        'one for you.',
                  ),
                  validator: (v) =>
                      parseRateBps(v ?? '') == null ? 'Enter a rate' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _hsn,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'HSN / SAC or product code (optional)',
                    helperText: 'Printed on the receipt exactly as entered.',
                    helperMaxLines: 2,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextFormField(
                      controller: _unit,
                      decoration: const InputDecoration(labelText: 'Unit'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _stock,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Brought',
                        hintText: 'optional',
                      ),
                      validator: (v) {
                        final text = (v ?? '').trim();
                        if (text.isEmpty) return null;
                        final n = int.tryParse(text);
                        return n == null || n < 0 ? 'A whole number' : null;
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              FilledButton(onPressed: _save, child: const Text('Save')),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final store = RegisterScope.read(context);
    final navigator = Navigator.of(context);
    final error = await store.saveProduct(
      id: widget.product?.id,
      name: _name.text,
      unitPrice: parseMoney(_price.text) ?? 0,
      taxRateBps: parseRateBps(_rate.text) ?? 0,
      hsn: _hsn.text,
      unitLabel: _unit.text,
      openingStock: int.tryParse(_stock.text.trim()) ?? 0,
    );
    if (!mounted) return;
    if (error != null) {
      say(context, error, bad: true);
      return;
    }
    navigator.pop();
  }
}

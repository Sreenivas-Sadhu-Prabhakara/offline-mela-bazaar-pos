import 'package:flutter/material.dart';

import '../domain/cart.dart';
import '../domain/money.dart';
import '../domain/sale.dart';
import '../domain/tax.dart';
import 'app_scope.dart';
import 'prompts.dart';
import 'receipt_sheet.dart';
import 'theme.dart';

/// Takes the money for whatever is on the counter.
Future<void> showCheckoutSheet(BuildContext context) => showModalBottomSheet(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => const _CheckoutSheet(),
);

class _CheckoutSheet extends StatefulWidget {
  const _CheckoutSheet();

  @override
  State<_CheckoutSheet> createState() => _CheckoutSheetState();
}

class _CheckoutSheetState extends State<_CheckoutSheet> {
  bool _interState = false;
  bool _wantCustomer = false;
  int _cashGiven = 0;
  final TextEditingController _name = TextEditingController();
  final TextEditingController _taxId = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // The overwhelmingly common case: the whole bill, in cash. Pre-filling it
    // means one tap ends a sale.
    final store = RegisterScope.read(context);
    final gross = store.cartGross;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) store.setTender(PayMethod.cash, gross);
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _taxId.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = RegisterScope.of(context);
    final register = store.register;
    final currency = register.currency;
    final cart = store.cart;
    final total = cart.totalFor(
      register.priceMode,
      register.regime,
      interState: _interState,
    );
    final tender = store.tender;
    final short = tender.shortBy(total.gross);
    final change = changeDue(
      gross: total.gross,
      cashGiven: _cashGiven,
      otherTenders: total.gross - (tender.amounts[PayMethod.cash] ?? 0),
    );
    final scheme = Theme.of(context).colorScheme;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: scheme.outlineVariant,
                  borderRadius: const BorderRadius.all(Radius.circular(2)),
                ),
              ),
            ),
            Text('To pay', style: Theme.of(context).textTheme.titleMedium),
            Text(
              formatMoney(total.gross, currency),
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            if (total.tax != 0)
              Text(
                '${register.priceMode == PriceMode.inclusive ? 'includes' : 'plus'}'
                ' ${formatMoney(total.tax, currency)} ${register.regime.label}',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            const SizedBox(height: 16),

            for (final method in PayMethod.values)
              _MethodRow(
                method: method,
                amount: tender.amounts[method] ?? 0,
                currency: currency,
                onTapAll: () {
                  for (final other in PayMethod.values) {
                    store.setTender(other, other == method ? total.gross : 0);
                  }
                  setState(() => _cashGiven = 0);
                },
                onEdit: () async {
                  final amount = await askMoney(
                    context,
                    title: 'Taken by ${method.label}',
                    currency: currency,
                    initial: tender.amounts[method] ?? 0,
                    helper: 'For a bill split across two ways of paying.',
                  );
                  if (amount != null) store.setTender(method, amount);
                },
                onReference: method.isCash
                    ? null
                    : () async {
                        final ref = await askText(
                          context,
                          title: '${method.label} reference',
                          initial: tender.references[method] ?? '',
                          hint: 'last 4 digits, or the UTR',
                          required: false,
                        );
                        if (ref != null) {
                          store.setTender(
                            method,
                            tender.amounts[method] ?? 0,
                            reference: ref,
                          );
                        }
                      },
                reference: tender.references[method] ?? '',
              ),

            if ((tender.amounts[PayMethod.cash] ?? 0) > 0) ...<Widget>[
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final given = await askMoney(
                          context,
                          title: 'Cash handed over',
                          currency: currency,
                          initial: _cashGiven,
                          helper:
                              'Only to work out the change. The receipt records '
                              'the bill, not the note you were given.',
                        );
                        if (given != null) setState(() => _cashGiven = given);
                      },
                      child: Text(
                        _cashGiven == 0
                            ? 'Work out the change'
                            : 'Given ${formatMoney(_cashGiven, currency)}',
                      ),
                    ),
                  ),
                  if (change > 0) ...<Widget>[
                    const SizedBox(width: 12),
                    Text(
                      'change ${formatMoney(change, currency)}',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.varianceInk(0, scheme),
                      ),
                    ),
                  ],
                ],
              ),
            ],

            if (register.regime == TaxRegime.gstIndia)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _interState,
                onChanged: (v) => setState(() => _interState = v),
                title: const Text('Buyer is from another state'),
                subtitle: const Text('Charges IGST instead of CGST + SGST'),
              ),

            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _wantCustomer,
              onChanged: (v) => setState(() => _wantCustomer = v),
              title: const Text('Put the buyer on the receipt'),
              subtitle: const Text('For a buyer who needs it for their books'),
            ),
            if (_wantCustomer) ...<Widget>[
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Buyer name'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _taxId,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  labelText: register.regime == TaxRegime.gstIndia
                      ? 'Buyer GSTIN (optional)'
                      : 'Buyer TIN (optional)',
                ),
              ),
              const SizedBox(height: 10),
            ],

            const SizedBox(height: 8),
            if (short != 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  short > 0
                      ? '${formatMoney(short, currency)} still to pay'
                      : '${formatMoney(-short, currency)} more than the bill — '
                            'fix the amounts',
                  style: TextStyle(
                    color: scheme.error,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            SizedBox(
              height: AppTheme.payButtonHeight,
              child: FilledButton(
                onPressed: short != 0 || _busy ? null : _finish,
                child: Text(
                  _busy ? 'Saving…' : 'Done — print receipt',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _finish() async {
    setState(() => _busy = true);
    final store = RegisterScope.read(context);
    final navigator = Navigator.of(context);
    final result = await store.checkout(
      interState: _interState,
      customerName: _wantCustomer ? _name.text : '',
      customerTaxId: _wantCustomer ? _taxId.text : '',
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (result.error != null) {
      say(context, result.error!, bad: true);
      return;
    }
    navigator.pop();
    if (!mounted) return;
    await showReceiptSheet(context, result.entry!);
  }
}

class _MethodRow extends StatelessWidget {
  const _MethodRow({
    required this.method,
    required this.amount,
    required this.currency,
    required this.onTapAll,
    required this.onEdit,
    required this.onReference,
    required this.reference,
  });

  final PayMethod method;
  final int amount;
  final Currency currency;
  final VoidCallback onTapAll;
  final VoidCallback onEdit;
  final VoidCallback? onReference;
  final String reference;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = amount > 0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Material(
              color: active
                  ? scheme.primaryContainer
                  : scheme.surfaceContainerHigh,
              borderRadius: const BorderRadius.all(Radius.circular(12)),
              child: InkWell(
                borderRadius: const BorderRadius.all(Radius.circular(12)),
                onTap: onTapAll,
                child: Container(
                  constraints: const BoxConstraints(
                    minHeight: AppTheme.tapTarget,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              method.label,
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                                color: active
                                    ? scheme.onPrimaryContainer
                                    : null,
                              ),
                            ),
                            if (reference.isNotEmpty)
                              Text(
                                'ref $reference',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (active)
                        Text(
                          formatMoney(amount, currency),
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Part of the bill by ${method.label}',
            icon: const Icon(Icons.call_split),
            onPressed: onEdit,
          ),
          if (onReference != null)
            IconButton(
              tooltip: '${method.label} reference',
              icon: const Icon(Icons.tag),
              onPressed: onReference,
            ),
        ],
      ),
    );
  }
}

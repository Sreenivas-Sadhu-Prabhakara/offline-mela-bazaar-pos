import 'package:flutter/material.dart';

import '../domain/money.dart';
import '../domain/sale.dart';
import 'app_scope.dart';
import 'prompts.dart';
import 'receipt_sheet.dart';
import 'theme.dart';

/// Gives part or all of a receipt back.
///
/// The amount is priced from the original receipt, never retyped, so the
/// credit note is always worth exactly what was charged.
Future<void> showRefundSheet(BuildContext context, SaleEntry sale) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _RefundSheet(sale: sale),
    );

class _RefundSheet extends StatefulWidget {
  const _RefundSheet({required this.sale});

  final SaleEntry sale;

  @override
  State<_RefundSheet> createState() => _RefundSheetState();
}

class _RefundSheetState extends State<_RefundSheet> {
  final Map<String, int> _qty = <String, int>{};
  PayMethod _method = PayMethod.cash;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _method = widget.sale.payments.isEmpty
        ? PayMethod.cash
        : widget.sale.payments.first.method;
  }

  @override
  Widget build(BuildContext context) {
    final store = RegisterScope.of(context);
    final register = store.register;
    final currency = register.currency;
    final scheme = Theme.of(context).colorScheme;
    final amount = register.refundGross(widget.sale.id, _qty);
    final anything = _qty.values.any((q) => q > 0);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            'Give back from ${register.receiptNumber(widget.sale.seq)}',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 4),
          Text(
            'The refund is priced from this receipt, so the customer gets back '
            'what they paid even if the price has changed since.',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 14),
          for (final line in widget.sale.lines)
            _LineRow(
              line: line,
              currency: currency,
              refundable: register.refundableQty(
                widget.sale.id,
                line.productId,
              ),
              chosen: _qty[line.productId] ?? 0,
              onChange: (delta) => setState(() {
                final allowed = register.refundableQty(
                  widget.sale.id,
                  line.productId,
                );
                final next = (_qty[line.productId] ?? 0) + delta;
                _qty[line.productId] = next < 0
                    ? 0
                    : next > allowed
                    ? allowed
                    : next;
              }),
            ),
          const Divider(height: 24),
          Text('Giving back', style: Theme.of(context).textTheme.titleMedium),
          Text(
            formatMoney(amount, currency),
            style: Theme.of(
              context,
            ).textTheme.headlineMedium?.copyWith(color: AppTheme.outInk),
          ),
          const SizedBox(height: 12),
          Text('How', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: <Widget>[
              for (final method in PayMethod.values)
                ChoiceChip(
                  label: Text(method.label),
                  selected: _method == method,
                  onSelected: (_) => setState(() => _method = method),
                ),
            ],
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: AppTheme.payButtonHeight,
            child: FilledButton(
              onPressed: !anything || _busy ? null : _finish,
              child: Text(
                _busy ? 'Saving…' : 'Give back and print a credit note',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Not now'),
          ),
        ],
      ),
    );
  }

  Future<void> _finish() async {
    setState(() => _busy = true);
    final store = RegisterScope.read(context);
    final navigator = Navigator.of(context);
    final note = await askText(
      context,
      title: 'Why?',
      hint: 'wrong size, chipped…',
      required: false,
    );
    if (!mounted) {
      return;
    }
    if (note == null) {
      setState(() => _busy = false);
      return;
    }
    final result = await store.refund(
      saleId: widget.sale.id,
      qtyByProduct: _qty,
      method: _method,
      note: note,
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

class _LineRow extends StatelessWidget {
  const _LineRow({
    required this.line,
    required this.currency,
    required this.refundable,
    required this.chosen,
    required this.onChange,
  });

  final SaleLine line;
  final Currency currency;
  final int refundable;
  final int chosen;
  final void Function(int delta) onChange;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(line.name, style: const TextStyle(fontSize: 16)),
                Text(
                  refundable == 0
                      ? 'all given back already'
                      : '$refundable of ${line.qty} can go back · '
                            '${formatMoney(line.unitPrice, currency)} each',
                  style: TextStyle(
                    fontSize: 13,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'One fewer',
            icon: const Icon(Icons.remove_circle_outline),
            onPressed: chosen == 0 ? null : () => onChange(-1),
          ),
          SizedBox(
            width: 28,
            child: Text(
              '$chosen',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
          IconButton(
            tooltip: 'One more',
            icon: const Icon(Icons.add_circle_outline),
            onPressed: chosen >= refundable ? null : () => onChange(1),
          ),
        ],
      ),
    );
  }
}

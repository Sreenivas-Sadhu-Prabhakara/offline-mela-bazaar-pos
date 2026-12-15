import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../domain/receipt.dart';
import '../domain/sale.dart';
import 'app_scope.dart';
import 'prompts.dart';
import 'refund_sheet.dart';
import 'theme.dart';

/// Shows a receipt exactly as it will come off the paper roll.
///
/// The text is the printable artefact: copy it into a message, hand it to a
/// Bluetooth printer's own app, or just hold the phone up. The app itself
/// sends nothing anywhere.
Future<void> showReceiptSheet(
  BuildContext context,
  SaleEntry entry, {
  bool withActions = false,
}) => showModalBottomSheet(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _ReceiptSheet(entry: entry, withActions: withActions),
);

class _ReceiptSheet extends StatelessWidget {
  const _ReceiptSheet({required this.entry, required this.withActions});

  final SaleEntry entry;
  final bool withActions;

  @override
  Widget build(BuildContext context) {
    final store = RegisterScope.of(context);
    final register = store.register;
    final text = formatReceipt(register, entry);
    final cancelled = register.isCancelled(entry.id);
    final refunds = register.refundsFor(entry.id);
    final scheme = Theme.of(context).colorScheme;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Center(
            child: Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: scheme.outlineVariant,
                borderRadius: const BorderRadius.all(Radius.circular(2)),
              ),
            ),
          ),
          if (cancelled)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                'This receipt was cancelled and does not count.',
                style: TextStyle(
                  color: AppTheme.outInk,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          if (refunds.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                refunds.length == 1
                    ? 'One refund has been raised against this receipt.'
                    : '${refunds.length} refunds have been raised against this '
                          'receipt.',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: const BorderRadius.all(Radius.circular(10)),
            ),
            child: SelectionArea(child: Text(text, style: receiptTextStyle)),
          ),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.copy_all_outlined),
                  label: const Text('Copy'),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: text));
                    if (context.mounted) say(context, 'Receipt copied');
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.ios_share),
                  label: const Text('Share'),
                  onPressed: () => SharePlus.instance.share(
                    ShareParams(
                      text: text,
                      subject: register.receiptNumber(entry.seq),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (withActions &&
              entry.kind == EntryKind.sale &&
              !cancelled) ...<Widget>[
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.undo),
                    label: const Text('Refund'),
                    onPressed: () async {
                      Navigator.of(context).pop();
                      await showRefundSheet(context, entry);
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.block),
                    label: const Text('Cancel receipt'),
                    onPressed: () => _cancel(context, entry),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Future<void> _cancel(BuildContext context, SaleEntry entry) async {
    final yes = await confirm(
      context,
      title: 'Cancel this receipt?',
      message:
          'It stays in the register with a cancellation note against it, and '
          'stops counting towards the day. Only possible while the day it was '
          'rung up in is still open.',
      confirmLabel: 'Cancel receipt',
      destructive: true,
    );
    if (!yes || !context.mounted) return;
    final note = await askText(
      context,
      title: 'Why?',
      hint: 'rung up twice, customer changed mind…',
      required: false,
    );
    if (note == null || !context.mounted) return;
    final navigator = Navigator.of(context);
    final result = await RegisterScope.read(
      context,
    ).cancelSale(entry.id, note: note);
    if (!context.mounted) return;
    if (result.error != null) {
      say(context, result.error!, bad: true);
      return;
    }
    navigator.pop();
  }
}

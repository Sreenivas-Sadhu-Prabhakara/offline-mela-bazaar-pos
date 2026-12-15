import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../domain/money.dart';
import '../domain/sale.dart';
import '../domain/tally.dart';
import 'app_scope.dart';
import 'prompts.dart';
import 'theme.dart';

/// Counts the day: what the register says should be there, against what is
/// actually in the cash box and in the payment apps.
Future<void> showDayCloseSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const _DayCloseSheet(),
    );

/// Shows a finished day's figures, read-only.
Future<void> showTallySheet(BuildContext context, DayTally tally) {
  final store = RegisterScope.read(context);
  final text = formatTally(
    tally,
    store.register.currency,
    stallName: store.register.stallName,
  );
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: const BorderRadius.all(Radius.circular(10)),
            ),
            child: SelectionArea(child: Text(text, style: receiptTextStyle)),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.copy_all_outlined),
            label: const Text('Copy'),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text));
              if (context.mounted) say(context, 'Day close copied');
            },
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    ),
  );
}

class _DayCloseSheet extends StatefulWidget {
  const _DayCloseSheet();

  @override
  State<_DayCloseSheet> createState() => _DayCloseSheetState();
}

class _DayCloseSheetState extends State<_DayCloseSheet> {
  final Map<PayMethod, int> _counted = <PayMethod, int>{};
  final TextEditingController _note = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = RegisterScope.of(context);
    final register = store.register;
    final session = register.currentSession;
    if (session == null) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Text('No day is open.'),
      );
    }
    final currency = register.currency;
    final scheme = Theme.of(context).colorScheme;

    // Recomputed against what has been typed so far, so the variance moves as
    // the stallholder counts.
    final tally = buildDayTally(
      session: session.copyWith(counted: _counted),
      entries: register.entries,
      cancelledEntryIds: register.cancelledEntryIds,
    );

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              'Close ${session.label}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              'Count the cash box and open your payment apps. Anything you '
              'leave blank is recorded as not counted, which is not the same '
              'as counting zero.',
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            _Figure(
              label: 'Receipts',
              value:
                  '${tally.saleCount}'
                  '${tally.refundCount > 0 ? ' · ${countOf(tally.refundCount, 'refund')}' : ''}',
            ),
            _Figure(label: 'Items sold', value: '${tally.itemsSold}'),
            _Figure(
              label: 'Taken today',
              value: formatMoney(tally.takings, currency),
            ),
            if (session.openingFloat != 0)
              _Figure(
                label: 'Change float',
                value: formatMoney(session.openingFloat, currency),
              ),
            if (tally.taxSummary.total.tax != 0)
              _Figure(
                label: register.regime.label,
                value: formatMoney(tally.taxSummary.total.tax, currency),
              ),
            const Divider(height: 28),

            for (final line in tally.methods)
              _MethodCount(
                line: line,
                currency: currency,
                onCount: () async {
                  final amount = await askMoney(
                    context,
                    title: 'Counted — ${line.method.label}',
                    currency: currency,
                    initial: _counted[line.method] ?? line.expected,
                    helper: line.method.isCash
                        ? 'Everything in the box, change float included.'
                        : 'The total your payment app shows for today.',
                  );
                  if (amount != null) {
                    setState(() => _counted[line.method] = amount);
                  }
                },
                onClear: _counted.containsKey(line.method)
                    ? () => setState(() => _counted.remove(line.method))
                    : null,
              ),

            if (tally.discrepancies.isNotEmpty) ...<Widget>[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.errorContainer,
                  borderRadius: const BorderRadius.all(Radius.circular(10)),
                ),
                child: Text(
                  tally.netVariance > 0
                      ? '${formatMoney(tally.netVariance, currency)} more than '
                            'the register expected. Write down why before you '
                            'close.'
                      : '${formatMoneyAbs(tally.netVariance, currency)} missing '
                            'against the register. Write down why before you '
                            'close.',
                  style: TextStyle(
                    color: scheme.onErrorContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],

            const SizedBox(height: 14),
            TextField(
              controller: _note,
              maxLines: 2,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Note for the day',
                hintText: 'gave wrong change on one sale…',
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: AppTheme.payButtonHeight,
              child: FilledButton(
                onPressed: _busy ? null : () => _close(tally),
                child: Text(
                  _busy ? 'Closing…' : 'Close the day',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Keep trading'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _close(DayTally tally) async {
    final yes = await confirm(
      context,
      title: 'Close the day?',
      message:
          'Once it is closed, nothing in this day can be changed. A sale from '
          'today can still be refunded, but the refund will belong to the next '
          'day you open — which is where the money actually comes out.',
      confirmLabel: 'Close',
    );
    if (!yes || !mounted) return;
    setState(() => _busy = true);
    final store = RegisterScope.read(context);
    final navigator = Navigator.of(context);
    final error = await store.closeDay(counted: _counted, note: _note.text);
    if (!mounted) return;
    setState(() => _busy = false);
    if (error != null) {
      say(context, error, bad: true);
      return;
    }
    navigator.pop();
    if (!mounted) return;
    final closed = store.register.sessions.last;
    await showTallySheet(context, store.register.tallyFor(closed));
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: <Widget>[
          Expanded(child: Text(label)),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class _MethodCount extends StatelessWidget {
  const _MethodCount({
    required this.line,
    required this.currency,
    required this.onCount,
    required this.onClear,
  });

  final MethodTally line;
  final Currency currency;
  final VoidCallback onCount;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final variance = line.variance;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  line.method.label,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  'expected ${formatMoney(line.expected, currency)}',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
                if (variance != null)
                  Text(
                    variance == 0
                        ? 'counted ${formatMoney(line.counted!, currency)} — matches'
                        : variance > 0
                        ? 'counted ${formatMoney(line.counted!, currency)} — '
                              'over ${formatMoneyAbs(variance, currency)}'
                        : 'counted ${formatMoney(line.counted!, currency)} — '
                              'short ${formatMoneyAbs(variance, currency)}',
                    style: TextStyle(
                      color: AppTheme.varianceInk(variance, scheme),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ),
          if (onClear != null)
            IconButton(
              tooltip: 'Not counted',
              icon: const Icon(Icons.backspace_outlined),
              onPressed: onClear,
            ),
          OutlinedButton(
            onPressed: onCount,
            child: Text(variance == null ? 'Count' : 'Recount'),
          ),
        ],
      ),
    );
  }
}

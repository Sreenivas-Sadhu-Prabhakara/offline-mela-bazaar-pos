import 'package:flutter/material.dart';

import '../domain/money.dart';
import '../domain/sale.dart';
import '../domain/tally.dart';
import 'app_scope.dart';
import 'day_close_sheet.dart';
import 'receipt_sheet.dart';
import 'theme.dart';

/// Every numbered entry in the register, newest first, grouped by trading day.
///
/// Nothing here can be edited. A receipt is corrected by raising another
/// entry against it, which is why a cancelled one is still on the list with a
/// line through it.
class SalesView extends StatelessWidget {
  const SalesView({super.key});

  @override
  Widget build(BuildContext context) {
    final store = RegisterScope.of(context);
    final register = store.register;
    if (register.entries.isEmpty) {
      return const _Empty();
    }

    final cancelled = register.cancelledEntryIds;
    final rows = <Widget>[];
    for (final session in register.sessions.reversed) {
      final mine = <SaleEntry>[
        for (final e in register.entries)
          if (e.sessionId == session.id) e,
      ];
      if (mine.isEmpty && session.isOpen) continue;
      rows.add(_DayHeader(tally: register.tallyFor(session)));
      for (final entry in mine.reversed) {
        rows.add(
          _EntryRow(entry: entry, cancelled: cancelled.contains(entry.id)),
        );
      }
    }

    return ListView(children: rows);
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.receipt_long_outlined, size: 56),
            const SizedBox(height: 14),
            Text(
              'No receipts yet',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              'Every sale, refund and cancellation lands here with its own '
              'number, in one unbroken series.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }
}

class _DayHeader extends StatelessWidget {
  const _DayHeader({required this.tally});

  final DayTally tally;

  @override
  Widget build(BuildContext context) {
    final store = RegisterScope.read(context);
    final currency = store.register.currency;
    final scheme = Theme.of(context).colorScheme;
    final session = tally.session;
    final variance = session.isOpen ? null : tally.netVariance;

    return Container(
      color: scheme.surfaceContainerHigh,
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  session.label,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(
                  '${formatMoney(tally.takings, currency)} taken · '
                  '${countOf(tally.saleCount, 'receipt')}'
                  '${tally.refundCount > 0 ? ' · ${countOf(tally.refundCount, 'refund')}' : ''}'
                  '${tally.cancellationCount > 0 ? ' · ${tally.cancellationCount} cancelled' : ''}',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
                if (variance != null && tally.discrepancies.isNotEmpty)
                  Text(
                    variance > 0
                        ? '${formatMoney(variance, currency)} over at the close'
                        : '${formatMoneyAbs(variance, currency)} short at the close',
                    style: TextStyle(
                      color: AppTheme.varianceInk(variance, scheme),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
          ),
          if (session.isOpen)
            TextButton(
              onPressed: () => showDayCloseSheet(context),
              child: const Text('Close'),
            )
          else
            IconButton(
              tooltip: 'Day close figures',
              icon: const Icon(Icons.summarize_outlined),
              onPressed: () => showTallySheet(context, tally),
            ),
        ],
      ),
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.entry, required this.cancelled});

  final SaleEntry entry;
  final bool cancelled;

  @override
  Widget build(BuildContext context) {
    final store = RegisterScope.read(context);
    final register = store.register;
    final currency = register.currency;
    final scheme = Theme.of(context).colorScheme;
    final struck = cancelled || entry.kind == EntryKind.cancellation;

    final subtitle = switch (entry.kind) {
      EntryKind.sale =>
        '${entry.lines.length} lines · '
            '${entry.payments.map((p) => p.method.label).join(' + ')}',
      EntryKind.refund =>
        'against ${register.receiptNumber(entry.refSeq)}'
            '${entry.note.isEmpty ? '' : ' · ${entry.note}'}',
      EntryKind.cancellation =>
        'cancels ${register.receiptNumber(entry.refSeq)}'
            '${entry.note.isEmpty ? '' : ' · ${entry.note}'}',
    };

    return ListTile(
      leading: Icon(switch (entry.kind) {
        EntryKind.sale => Icons.receipt_outlined,
        EntryKind.refund => Icons.undo,
        EntryKind.cancellation => Icons.block,
      }, color: entry.kind == EntryKind.sale ? null : AppTheme.outInk),
      title: Text(
        '${register.receiptNumber(entry.seq)}  ·  ${_time(entry.at)}',
        style: TextStyle(
          fontWeight: FontWeight.w600,
          decoration: struck ? TextDecoration.lineThrough : null,
        ),
      ),
      subtitle: Text(
        subtitle,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: scheme.onSurfaceVariant),
      ),
      trailing: Text(
        entry.kind == EntryKind.cancellation
            ? '—'
            : '${entry.isNegative ? '-' : ''}'
                  '${formatMoney(entry.grossAbs, currency)}',
        style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: entry.isNegative ? AppTheme.outInk : null,
          decoration: struck ? TextDecoration.lineThrough : null,
        ),
      ),
      onTap: () => showReceiptSheet(context, entry, withActions: true),
    );
  }

  String _time(DateTime at) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(at.hour)}:${two(at.minute)}';
  }
}

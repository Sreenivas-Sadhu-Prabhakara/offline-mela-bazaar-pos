import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../domain/export.dart';
import '../domain/money.dart';
import '../domain/tax.dart';
import 'app_scope.dart';
import 'catalog_screen.dart';
import 'prompts.dart';
import 'theme.dart';

/// The stall's own details, the tax rules it trades under, and the way the
/// record gets off the phone.
class SettingsView extends StatelessWidget {
  const SettingsView({super.key});

  @override
  Widget build(BuildContext context) {
    final store = RegisterScope.of(context);
    final register = store.register;
    final scheme = Theme.of(context).colorScheme;

    return ListView(
      children: <Widget>[
        _Heading('The stall'),
        ListTile(
          title: const Text('Stall or business name'),
          subtitle: Text(
            register.stallName.isEmpty ? 'not set' : register.stallName,
          ),
          onTap: () async {
            final value = await askText(
              context,
              title: 'Stall or business name',
              initial: register.stallName,
              hint: 'printed at the top of every receipt',
            );
            if (value != null) await store.updateSettings(stallName: value);
          },
        ),
        ListTile(
          title: const Text('Address'),
          subtitle: Text(
            register.address.isEmpty ? 'not set' : register.address,
          ),
          onTap: () async {
            final value = await askText(
              context,
              title: 'Address',
              initial: register.address,
              required: false,
            );
            if (value != null) await store.updateSettings(address: value);
          },
        ),
        ListTile(
          title: const Text('Receipt number prefix'),
          subtitle: Text(
            '${register.stallCode} — next receipt '
            '${register.receiptNumber(register.nextSeq)}',
          ),
          onTap: () async {
            final value = await askText(
              context,
              title: 'Receipt number prefix',
              initial: register.stallCode,
              hint: 'S1, A12 — keeps two stalls apart',
            );
            if (value != null) await store.updateSettings(stallCode: value);
          },
        ),

        _Heading('Tax'),
        ListTile(
          title: const Text('Which rules you trade under'),
          subtitle: Text(register.regime.label),
          onTap: () => _pickRegime(context),
        ),
        ListTile(
          title: Text(
            register.regime == TaxRegime.gstIndia
                ? 'GSTIN'
                : register.regime == TaxRegime.vatPhilippines
                ? 'TIN'
                : 'Registration number',
          ),
          subtitle: Text(register.taxId.isEmpty ? 'not set' : register.taxId),
          enabled: register.regime != TaxRegime.none,
          onTap: () async {
            final value = await askText(
              context,
              title: 'Your registration number',
              initial: register.taxId,
              required: false,
            );
            if (value != null) await store.updateSettings(taxId: value);
          },
        ),
        SwitchListTile(
          title: const Text('Prices include tax'),
          subtitle: Text(
            register.priceMode == PriceMode.inclusive
                ? 'The price on the tag is what the customer pays. Tax is '
                      'backed out of it.'
                : 'Tax is added on top of the price on the tag.',
          ),
          value: register.priceMode == PriceMode.inclusive,
          onChanged: register.regime == TaxRegime.none
              ? null
              : (value) => store.updateSettings(
                  priceMode: value ? PriceMode.inclusive : PriceMode.exclusive,
                ),
        ),
        ListTile(
          title: const Text('Default rate for a new catalogue line'),
          subtitle: Text(
            <String>[
              formatRateBps(register.defaultTaxRateBps),
              ?staleGstRateNote(register.regime, register.defaultTaxRateBps),
            ].join(' · '),
          ),
          enabled: register.regime != TaxRegime.none,
          onTap: () async {
            final value = await askText(
              context,
              title: 'Default rate, in percent',
              initial: formatRateBps(
                register.defaultTaxRateBps,
              ).replaceAll('%', ''),
              hint: 'check current rules for your goods',
            );
            final bps = value == null ? null : parseRateBps(value);
            if (bps != null) {
              await store.updateSettings(defaultTaxRateBps: bps);
            } else if (value != null && context.mounted) {
              say(context, 'That is not a rate', bad: true);
            }
          },
        ),
        ListTile(
          title: const Text('Receipt footer'),
          subtitle: Text(
            register.receiptFooter.isEmpty
                ? 'nothing printed'
                : register.receiptFooter,
          ),
          onTap: () async {
            final value = await askText(
              context,
              title: 'Receipt footer',
              initial: register.receiptFooter,
              hint: 'your permit or accreditation wording, a thank-you',
              required: false,
            );
            if (value != null) {
              await store.updateSettings(receiptFooter: value);
            }
          },
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Text(
            'This app prints what you enter and nothing else. It does not '
            'generate permit, accreditation or series numbers, and it does not '
            'know your rates — those come from the rules that apply to your '
            'registration, which change. Check current rules.'
            '${register.regime == TaxRegime.vatPhilippines ? ' $phNotRegisteredInvoice' : ''}',
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 14),
          ),
        ),

        _Heading('Money'),
        ListTile(
          title: const Text('Currency'),
          subtitle: Text(
            '${register.currency.code} ${register.currency.symbol}',
          ),
          onTap: () => _pickCurrency(context),
        ),

        _Heading('Catalogue'),
        ListTile(
          leading: const Icon(Icons.inventory_2_outlined),
          title: const Text('What you are selling'),
          subtitle: Text('${register.products.length} lines'),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const CatalogScreen()),
          ),
        ),

        _Heading('Taking the record off the phone'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: Text(
            'There is no sync and no server: the register is on this phone '
            'only. When you are back on a signal, send these to yourself or '
            'your accountant. If the phone is lost, so is everything that was '
            'never exported.',
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 14),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.table_view_outlined),
          title: const Text('Sales, line by line (CSV)'),
          onTap: () => _share(context, salesCsv(register), 'sales'),
        ),
        ListTile(
          leading: const Icon(Icons.summarize_outlined),
          title: Text('Tax by rate (CSV)'),
          onTap: () => _share(context, taxSummaryCsv(register), 'tax'),
        ),
        ListTile(
          leading: const Icon(Icons.inventory_outlined),
          title: const Text('Stock and takings (CSV)'),
          onTap: () => _share(context, stockCsv(register), 'stock'),
        ),
        ListTile(
          leading: const Icon(Icons.short_text),
          title: const Text('Fair summary (text)'),
          onTap: () => _share(context, formatFairSummary(register), 'summary'),
        ),
        ListTile(
          leading: const Icon(Icons.data_object),
          title: const Text('The whole register, as stored (JSON)'),
          subtitle: const Text('Everything, exactly as the phone holds it'),
          onTap: () async {
            final raw = store.rawDocument();
            if (raw == null) {
              if (context.mounted) say(context, 'Nothing stored yet');
              return;
            }
            await Clipboard.setData(ClipboardData(text: raw));
            if (context.mounted) say(context, 'Copied to the clipboard');
          },
        ),

        _Heading('Danger'),
        ListTile(
          leading: Icon(Icons.delete_forever, color: AppTheme.outInk),
          title: Text(
            'Delete everything on this phone',
            style: TextStyle(color: AppTheme.outInk),
          ),
          subtitle: const Text(
            'Receipts, catalogue, trading days. There is no copy anywhere '
            'else.',
          ),
          onTap: () async {
            final yes = await confirm(
              context,
              title: 'Delete the whole register?',
              message:
                  'Every receipt, every day and the catalogue. This cannot be '
                  'undone and there is no backup but the files you exported '
                  'yourself.',
              confirmLabel: 'Delete everything',
              destructive: true,
            );
            if (yes) await store.deleteEverything();
          },
        ),

        const Padding(
          padding: EdgeInsets.fromLTRB(16, 20, 16, 8),
          child: Text(
            'Offline Mela/Bazaar POS · part of Open MSME · MIT licensed.\n'
            'No account, no server, no analytics. This app makes no network '
            'calls of any kind.',
            style: TextStyle(fontSize: 13),
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }

  Future<void> _share(BuildContext context, String text, String kind) async {
    final store = RegisterScope.read(context);
    await SharePlus.instance.share(
      ShareParams(
        text: text,
        subject: exportFileName(store.register, kind, DateTime.now()),
      ),
    );
  }

  Future<void> _pickRegime(BuildContext context) async {
    final store = RegisterScope.read(context);
    final chosen = await showDialog<TaxRegime>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Which rules you trade under'),
        children: <Widget>[
          for (final regime in TaxRegime.values)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(regime),
              child: ListTile(
                title: Text(regime.label),
                subtitle: Text(switch (regime) {
                  TaxRegime.gstIndia =>
                    'India. Receipts say "${regime.documentTitle}" and split '
                        'tax into CGST + SGST, or IGST for another state.',
                  TaxRegime.vatPhilippines =>
                    'Philippines. Receipts say "${regime.documentTitle}" and '
                        'show one VAT figure: under RA 11976 the invoice is the '
                        'sales document. $phNotRegisteredInvoice',
                  TaxRegime.none =>
                    'Not registered, or exempt. No tax is charged and none is '
                        'shown. In the Philippines a BIR-registered seller, VAT '
                        'or not, must still issue registered invoices (RA 11976).',
                }),
              ),
            ),
        ],
      ),
    );
    if (chosen != null) await store.updateSettings(regime: chosen);
  }

  Future<void> _pickCurrency(BuildContext context) async {
    final store = RegisterScope.read(context);
    final chosen = await showDialog<Currency>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Currency'),
        children: <Widget>[
          for (final currency in Currency.values)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(currency),
              child: Text('${currency.code}  ${currency.symbol}'),
            ),
        ],
      ),
    );
    if (chosen != null) await store.updateSettings(currency: chosen);
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 6),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../domain/money.dart';

/// Asks for one amount and gives it back in minor units, or null if the
/// stallholder backed out.
///
/// The field is validated with the same [parseMoney] the rest of the app uses,
/// so there is one definition of what a valid amount looks like.
Future<int?> askMoney(
  BuildContext context, {
  required String title,
  required Currency currency,
  int initial = 0,
  String? helper,
}) {
  final controller = TextEditingController(
    text: initial == 0 ? '' : minorToInputString(initial),
  );
  final formKey = GlobalKey<FormState>();
  return showDialog<int>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Form(
        key: formKey,
        child: TextFormField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            prefixText: '${currency.symbol} ',
            helperText: helper,
            helperMaxLines: 3,
          ),
          validator: (value) =>
              parseMoney(value ?? '') == null ? 'Enter an amount' : null,
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (formKey.currentState?.validate() ?? false) {
              Navigator.of(context).pop(parseMoney(controller.text));
            }
          },
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

/// Asks for one line of text, or null if the stallholder backed out.
Future<String?> askText(
  BuildContext context, {
  required String title,
  String initial = '',
  String? hint,
  bool required = true,
}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: hint),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final text = controller.text.trim();
            if (required && text.isEmpty) return;
            Navigator.of(context).pop(text);
          },
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

/// A yes/no the stallholder has to mean.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Yes',
  bool destructive = false,
}) async {
  final answer = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: destructive
              ? FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                  foregroundColor: Theme.of(context).colorScheme.onError,
                )
              : null,
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return answer ?? false;
}

/// One place to put a message in front of the stallholder, so every screen
/// reports a refusal the same way.
void say(BuildContext context, String message, {bool bad = false}) {
  final scheme = Theme.of(context).colorScheme;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(message),
      backgroundColor: bad ? scheme.error : null,
      duration: Duration(seconds: bad ? 5 : 2),
    ),
  );
}

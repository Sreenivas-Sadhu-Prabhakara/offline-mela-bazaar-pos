import 'package:flutter/widgets.dart';

import '../data/register_store.dart';

/// Hands the register down the widget tree and rebuilds the screens above it
/// when it changes.
///
/// One small [InheritedNotifier] instead of a state-management package: the
/// app has exactly one piece of shared state, and a dependency that has to be
/// justified in the README should buy more than this.
class RegisterScope extends InheritedNotifier<RegisterStore> {
  const RegisterScope({
    required RegisterStore super.notifier,
    required super.child,
    super.key,
  });

  static RegisterStore of(BuildContext context) {
    final store = context
        .dependOnInheritedWidgetOfExactType<RegisterScope>()
        ?.notifier;
    assert(store != null, 'No RegisterScope above this widget');
    return store!;
  }

  /// For callbacks that only need to act, not rebuild.
  static RegisterStore read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<RegisterScope>();
    assert(scope?.notifier != null, 'No RegisterScope above this widget');
    return scope!.notifier!;
  }
}

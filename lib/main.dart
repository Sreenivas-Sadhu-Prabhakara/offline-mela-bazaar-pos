import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/register_repository.dart';
import 'data/register_store.dart';
import 'ui/app_scope.dart';
import 'ui/home_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // If the phone will not give the app its own storage, the till still opens
  // and still adds up — it just cannot keep anything. The home screen says so
  // in a strip the stallholder cannot miss, rather than the app refusing to
  // start in the middle of a fair.
  RegisterRepository repository;
  try {
    repository = RegisterRepository(await SharedPreferences.getInstance());
  } on Exception {
    repository = RegisterRepository.unavailable();
  }

  runApp(MelaPosApp(store: RegisterStore(repository)));
}

class MelaPosApp extends StatefulWidget {
  const MelaPosApp({required this.store, super.key});

  final RegisterStore store;

  @override
  State<MelaPosApp> createState() => _MelaPosAppState();
}

class _MelaPosAppState extends State<MelaPosApp> {
  @override
  void dispose() {
    widget.store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RegisterScope(
      notifier: widget.store,
      child: MaterialApp(
        title: 'Mela POS',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        home: const HomeScreen(),
      ),
    );
  }
}

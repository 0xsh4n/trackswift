import 'dart:async';

// Flutter SDK material API remains in use until a dependency change is approved.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'security/lock_controller.dart';
import 'data/ledger.dart';
import 'ui/ledger_page.dart';
import 'ui/app_text.dart';
import 'ui/lock_screen.dart';

final lockProvider = Provider<LockController>(
  (ref) => throw StateError('Lock not initialized'),
);
final ledgerProvider = Provider<Ledger>(
  (ref) => throw StateError('Ledger not initialized'),
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final lock = LockController(const SecureLockStore(), AndroidPinHasher());
  await lock.load();
  late final Ledger db;
  try {
    db = await Ledger.open();
  } catch (_) {
    runApp(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: Text(
              'Local storage could not be opened. Restart the app and check available device storage.',
            ),
          ),
        ),
      ),
    );
    return;
  }
  runApp(
    ProviderScope(
      overrides: [
        lockProvider.overrideWithValue(lock),
        ledgerProvider.overrideWithValue(db),
      ],
      child: const KitchenApp(),
    ),
  );
}

ThemeData kitchenTheme(Brightness brightness) {
  final colors = ColorScheme.fromSeed(
    seedColor: const Color(0xff176b58),
    brightness: brightness,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size(48, 56)),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
    ),
  );
}

class KitchenApp extends ConsumerStatefulWidget {
  const KitchenApp({super.key});
  @override
  ConsumerState<KitchenApp> createState() => _KitchenAppState();
}

class _KitchenAppState extends ConsumerState<KitchenApp>
    with WidgetsBindingObserver {
  late final LockController lock = ref.read(lockProvider);
  late final GoRouter router;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    router = GoRouter(
      initialLocation: '/sell',
      refreshListenable: lock,
      redirect: (context, state) {
        final path = state.uri.path;
        if (lock.role == null) return path == '/lock' ? null : '/lock';
        if (path == '/lock') return '/sell';
        if (lock.role == Role.staff &&
            !['/sell', '/today', '/expenses'].contains(path))
          return '/sell';
        return null;
      },
      routes: [
        GoRoute(
          path: '/lock',
          builder: (_, _) => ListenableBuilder(
            listenable: lock,
            builder: (_, _) => LockScreen(controller: lock),
          ),
        ),
        for (final entry in pages.entries)
          GoRoute(
            path: entry.key,
            builder: (_, _) => LedgerPage(
              path: entry.key,
              lock: lock,
              db: ref.read(ledgerProvider),
            ),
          ),
      ],
    );
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (lock.waitSeconds > 0 || _waiting) {
        _waiting = lock.waitSeconds > 0;
        lock.tick();
      }
    });
  }

  bool _waiting = false;
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && !lock.externalActivity)
      lock.lock();
  }

  @override
  void dispose() {
    timer?.cancel();
    router.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: AppText.app,
    theme: kitchenTheme(Brightness.light),
    darkTheme: kitchenTheme(Brightness.dark),
    routerConfig: router,
  );
}

const pages = {
  '/sell': AppText.sell,
  '/today': AppText.today,
  '/expenses': AppText.expenses,
  '/reports': AppText.reports,
  '/items': AppText.items,
  '/settings': AppText.settings,
  '/close': 'Close day',
};

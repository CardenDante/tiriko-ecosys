import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'auth.dart';
import 'live.dart';
import 'screens/login.dart';
import 'screens/pin.dart';
import 'screens/shell.dart';
import 'widgets.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final auth = Auth()..start();
  runApp(MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: auth),
      Provider(create: (_) => Live(auth.api)),
    ],
    child: const TirikoApp(),
  ));
}

class TirikoApp extends StatefulWidget {
  const TirikoApp({super.key});
  @override
  State<TirikoApp> createState() => _TirikoAppState();
}

class _TirikoAppState extends State<TirikoApp> with WidgetsBindingObserver {
  static const lockAfter = Duration(minutes: 2);
  DateTime? _pausedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Lock the app when it has been in the background for a while.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _pausedAt = DateTime.now();
    if (state == AppLifecycleState.resumed && _pausedAt != null) {
      if (DateTime.now().difference(_pausedAt!) > lockAfter) context.read<Auth>().lock();
      _pausedAt = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = context.watch<Auth>().status;
    return MaterialApp(
      title: 'Tiriko',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: teal, primary: teal, secondary: navy, surface: Colors.white),
        scaffoldBackgroundColor: const Color(0xFFF4F6F8),
        appBarTheme: const AppBarTheme(backgroundColor: Colors.white, foregroundColor: navy, elevation: 0),
        cardTheme: const CardThemeData(elevation: 0, color: Colors.white, margin: EdgeInsets.symmetric(vertical: 4, horizontal: 2)),
        useMaterial3: true,
      ),
      home: switch (status) {
        AuthStatus.starting => const Scaffold(body: Center(child: CircularProgressIndicator())),
        AuthStatus.loggedOut => const LoginScreen(),
        AuthStatus.needsPin => const PinScreen(key: ValueKey('setup'), setup: true),
        AuthStatus.locked => const PinScreen(key: ValueKey('unlock'), setup: false),
        AuthStatus.ready => const Shell(),
      },
    );
  }
}

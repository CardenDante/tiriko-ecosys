import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth.dart';
import '../live.dart';
import '../widgets.dart';
import 'alerts.dart';
import 'borehole.dart';
import 'building.dart';
import 'home.dart';
import 'money.dart';
import 'reports.dart';
import 'settings.dart';
import 'station_detail.dart';
import 'stations.dart';

/// Main navigation, by role. Owner/admin: the full app. Attendant: their
/// station and alerts. Customer: their own building.
class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;
  StreamSubscription? _alerts;

  @override
  void initState() {
    super.initState();
    final live = context.read<Live>();
    live.connect();
    _alerts = live.alerts.listen((a) {
      if (!mounted || a['status'] != 'open') return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(a['message'] ?? 'New alert'),
        backgroundColor: a['severity'] == 'critical' ? Colors.red.shade800 : navy,
        action: SnackBarAction(
            label: 'View',
            textColor: Colors.white,
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AlertsScreen()))),
      ));
    });
  }

  @override
  void dispose() {
    _alerts?.cancel();
    context.read<Live>().disconnect();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<Auth>();
    final user = auth.user ?? {};

    final List<(IconData, String, Widget)> tabs = switch (auth.role) {
      'attendant' => [
          (Icons.store, 'Station', StationDetailScreen(id: user['station_id'] ?? '')),
          (Icons.notifications_outlined, 'Alerts', const AlertsScreen()),
          (Icons.person_outline, 'Account', const _AccountScreen()),
        ],
      'customer' => [
          (Icons.home_outlined, 'My building', BuildingScreen(id: user['building_account_id'] ?? '')),
          (Icons.person_outline, 'Account', const _AccountScreen()),
        ],
      _ => [
          (Icons.dashboard_outlined, 'Home', const HomeScreen()),
          (Icons.store_outlined, 'Stations', const StationsScreen()),
          (Icons.water_drop_outlined, 'Borehole', const BoreholeScreen()),
          (Icons.payments_outlined, 'Money', const MoneyScreen()),
          (Icons.menu, 'More', const _MoreScreen()),
        ],
    };

    final tab = _tab.clamp(0, tabs.length - 1);
    return Scaffold(
      body: IndexedStack(index: tab, children: [for (final t in tabs) t.$3]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [for (final t in tabs) NavigationDestination(icon: Icon(t.$1), label: t.$2)],
      ),
    );
  }
}

class _MoreScreen extends StatelessWidget {
  const _MoreScreen();

  @override
  Widget build(BuildContext context) {
    void open(Widget w) => Navigator.push(context, MaterialPageRoute(builder: (_) => w));
    return Scaffold(
      appBar: AppBar(title: const Text('More')),
      body: ListView(children: [
        ListTile(leading: const Icon(Icons.bar_chart), title: const Text('Reports'), onTap: () => open(const ReportsScreen())),
        ListTile(leading: const Icon(Icons.notifications_outlined), title: const Text('Alerts'), onTap: () => open(const AlertsScreen())),
        ListTile(leading: const Icon(Icons.settings_outlined), title: const Text('Settings'), onTap: () => open(const SettingsScreen())),
      ]),
    );
  }
}

class _AccountScreen extends StatelessWidget {
  const _AccountScreen();

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<Auth>();
    return Scaffold(
      appBar: AppBar(title: const Text('Account')),
      body: ListView(children: [
        ListTile(
          leading: const Icon(Icons.person_outline),
          title: Text(auth.user?['name'] ?? ''),
          subtitle: Text('${auth.user?['phone'] ?? auth.user?['email'] ?? ''} · ${auth.role}'),
        ),
        ListTile(leading: const Icon(Icons.lock_outline), title: const Text('Lock now'), onTap: auth.lock),
        ListTile(leading: const Icon(Icons.logout), title: const Text('Log out'), onTap: auth.logout),
      ]),
    );
  }
}

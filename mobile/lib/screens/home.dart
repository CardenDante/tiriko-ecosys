import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth.dart';
import '../format.dart';
import '../widgets.dart';
import 'alerts.dart';
import 'station_detail.dart';

/// Today at a glance: water pumped, received, sold, money, losses, alerts.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = context.read<Auth>().api;
    return Scaffold(
      appBar: AppBar(title: const Text('Today')),
      body: Loader(
        scopes: const ['*'],
        load: () => api.get('/dashboard'),
        builder: (context, data, reload) {
          final d = data['dashboard'] as Map;
          final alerts = (data['alerts'] as List).cast<Map>();
          final stations = (d['stations'] as List).cast<Map>();
          return ListView(padding: const EdgeInsets.all(12), children: [
            StatGrid([
              StatCard('Pumped', litres(d['pumped_l']), hint: 'from the borehole'),
              StatCard('Received', litres(d['received_by_stations_l']), hint: 'by stations'),
              StatCard('Collected', kes(d['collected'])),
              StatCard('Unpaid bills', kes(d['unpaid']), bad: toD(d['unpaid']) > 0),
              StatCard('Jerricans', litres(d['jerrican_l'])),
              StatCard('Trucks', litres(d['truck_l'])),
              StatCard('Buildings', litres(d['building_l'])),
              StatCard('Alerts', '${d['open_alerts']}',
                  hint: '${d['unmatched_payments']} unmatched payments',
                  bad: (d['open_alerts'] as num) > 0,
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AlertsScreen()))),
            ]),
            const SectionTitle('Stations'),
            for (final s in stations)
              Card(
                child: ListTile(
                  title: Text(s['station']['name']),
                  subtitle: Text('In ${litres(s['inflow_l'])} · Sold ${litres(s['sold_l'])} · ${kes(s['collected'])}'),
                  trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                    StatusChip(s['online'] == true ? 'online' : 'offline'),
                    const SizedBox(height: 4),
                    Text('Loss ${pct(s['loss_pct'])}',
                        style: TextStyle(fontSize: 12, color: toD(s['loss_pct']) > 10 ? Colors.red.shade700 : null)),
                  ]),
                  onTap: () => Navigator.push(
                      context, MaterialPageRoute(builder: (_) => StationDetailScreen(id: s['station']['id']))),
                ),
              ),
            SectionTitle('Open alerts',
                trailing: TextButton(
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AlertsScreen())),
                    child: const Text('All'))),
            if (alerts.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('No open alerts.')),
            for (final a in alerts.take(5)) AlertTile(a, onChanged: reload),
          ]);
        },
      ),
    );
  }
}

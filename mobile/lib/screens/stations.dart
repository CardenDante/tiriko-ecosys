import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth.dart';
import '../format.dart';
import '../widgets.dart';
import 'station_detail.dart';

class StationsScreen extends StatelessWidget {
  const StationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = context.read<Auth>().api;
    return Scaffold(
      appBar: AppBar(title: const Text('Stations')),
      body: Loader(
        scopes: const ['station:'],
        load: () => api.get('/stations'),
        builder: (context, data, _) {
          final list = (data['stations'] as List).cast<Map>();
          return ListView(padding: const EdgeInsets.all(12), children: [
            for (final s in list)
              Card(
                child: ListTile(
                  leading: Icon(s['kind'] == 'main' ? Icons.water_drop : Icons.store, color: teal),
                  title: Text(s['name']),
                  subtitle: Text(s['kind'] == 'main' ? 'Borehole and main tanks' : 'Supplied from the main tanks'),
                  trailing: Text('seen ${when(s['last_seen_at'])}', style: const TextStyle(fontSize: 12)),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => StationDetailScreen(id: s['id']))),
                ),
              ),
          ]);
        },
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../api.dart';
import '../auth.dart';
import '../format.dart';
import '../widgets.dart';

/// Water pumped today and this month, borehole meter status, and monthly
/// abstraction for the WRA.
class BoreholeScreen extends StatelessWidget {
  const BoreholeScreen({super.key});

  Future<Json> _load(Auth auth) async {
    final stations = ((await auth.api.get('/stations'))['stations'] as List).cast<Map>();
    final main = stations.where((s) => s['kind'] == 'main').firstOrNull;
    if (main == null) return {'meter': null};
    final detail = await auth.api.get('/stations/${main['id']}');
    final meter = (detail['meters'] as List).cast<Map>().where((m) => m['kind'] == 'borehole').firstOrNull;
    if (meter == null) return {'meter': null};
    final month = await auth.api.get('/meters/${meter['id']}/series', query: {'range': 'month'});
    final year = await auth.api.get('/meters/${meter['id']}/series', query: {'range': 'year'});
    final day = await auth.api.get('/meters/${meter['id']}/series', query: {'range': 'day'});
    return {'meter': meter, 'station': detail['station'], 'month': month['points'], 'year': year['points'], 'day': day['points']};
  }

  double _sum(List points, bool Function(DateTime) keep) =>
      points.cast<Map>().where((p) => keep(parseTime(p['at'])!)).fold(0.0, (a, p) => a + toD(p['litres']));

  @override
  Widget build(BuildContext context) {
    final auth = context.read<Auth>();
    return Scaffold(
      appBar: AppBar(title: const Text('Borehole')),
      body: Loader(
        scopes: const ['station:'],
        load: () => _load(auth),
        builder: (context, data, _) {
          final meter = data['meter'] as Map?;
          if (meter == null) {
            return ListView(children: const [Padding(padding: EdgeInsets.all(24), child: Text('No borehole meter set up yet.'))]);
          }
          final now = DateTime.now();
          final today = _sum(data['day'] as List, (_) => true);
          final thisMonth = _sum(data['month'] as List, (t) => t.month == now.month && t.year == now.year);
          final months = (data['year'] as List).cast<Map>().reversed.toList();
          final lastSeen = parseTime(meter['last_reading_at']);
          final stale = lastSeen == null || now.difference(lastSeen).inMinutes > 15;

          return ListView(padding: const EdgeInsets.all(12), children: [
            StatGrid([
              StatCard('Pumped today', litres(today)),
              StatCard('This month', '${(thisMonth / 1000).toStringAsFixed(1)} m³'),
              StatCard('Meter register', litres(meter['last_reading_l'])),
              StatCard('Meter status', stale ? 'No data' : 'Reporting', bad: stale, hint: 'last ${when(meter['last_reading_at'])}'),
            ]),
            const SectionTitle('WRA abstraction (m³ per month)'),
            Card(
              child: Column(children: [
                for (final m in months)
                  ListTile(
                    dense: true,
                    title: Text(DateFormat('MMMM yyyy').format(parseTime(m['at'])!)),
                    trailing: Text('${(toD(m['litres']) / 1000).toStringAsFixed(1)} m³',
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                if (months.isEmpty) const ListTile(title: Text('No readings yet')),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text('Meter: ${meter['name']} · serial ${meter['serial']}', style: const TextStyle(fontSize: 12)),
            ),
          ]);
        },
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth.dart';
import '../format.dart';
import '../widgets.dart';
import 'building.dart';

/// One station: today's water, sales points, buildings and valve buttons.
class StationDetailScreen extends StatelessWidget {
  const StationDetailScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) {
    final auth = context.read<Auth>();
    return Loader(
      scopes: ['station:$id'],
      load: () => auth.api.get('/stations/$id'),
      builder: (context, data, reload) {
        final s = data['station'] as Map;
        final t = data['today'] as Map?;
        final sps = (data['sales_points'] as List).cast<Map>();
        final buildings = (data['buildings'] as List).cast<Map>();
        final meters = (data['meters'] as List).cast<Map>();
        final tariffs = data['tariffs'] as Map;

        return Scaffold(
          appBar: AppBar(title: Text(s['name'])),
          body: ListView(padding: const EdgeInsets.all(12), children: [
            if (t != null)
              StatGrid([
                StatCard(s['kind'] == 'main' ? 'Pumped today' : 'Received today', litres(t['inflow_l'])),
                StatCard('Losses', pct(t['loss_pct']), hint: litres(t['loss_l']), bad: toD(t['loss_pct']) > 10),
                StatCard('Jerricans', litres(t['jerrican_l'])),
                StatCard('Trucks', litres(t['truck_l'])),
                StatCard('Buildings', litres(t['building_l'])),
                StatCard('Controller', s['controller_id'] ?? '—', hint: 'seen ${when(s['last_seen_at'])}'),
              ]),
            if (tariffs.isNotEmpty) ...[
              const SectionTitle('Prices'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Wrap(spacing: 18, runSpacing: 6, children: [
                    if (tariffs['jerrican'] != null) Text('Jerrican ${kes(tariffs['jerrican']['unit_price'])} / 20 L'),
                    if (tariffs['truck'] != null) Text('Truck ${kes(tariffs['truck']['unit_price'])} / m³'),
                    if (tariffs['building'] != null) Text('Building ${kes(tariffs['building']['unit_price'])} / m³'),
                  ]),
                ),
              ),
            ],
            if (sps.isNotEmpty) const SectionTitle('Sales points'),
            for (final sp in sps)
              Card(
                child: ListTile(
                  leading: Icon(sp['kind'] == 'truck' ? Icons.local_shipping : Icons.water, color: teal),
                  title: Text(sp['name']),
                  subtitle: Row(children: [
                    StatusChip(sp['meter']?['valve_state'] ?? 'unknown'),
                    const SizedBox(width: 8),
                    Text(litres(sp['meter']?['last_reading_l'])),
                  ]),
                  trailing: auth.isOwner && sp['meter'] != null ? _ValveButtons(meter: sp['meter'], name: sp['name']) : null,
                ),
              ),
            if (buildings.isNotEmpty) const SectionTitle('Buildings'),
            for (final b in buildings)
              Card(
                child: ListTile(
                  title: Text(b['name']),
                  subtitle: Text(b['billing_mode'] == 'prepaid'
                      ? 'Prepaid · credit ${kes(b['credit_balance'])}'
                      : 'Monthly bill · owes ${kes(b['balance'])}'),
                  trailing: StatusChip(b['supply_state']),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => BuildingScreen(id: b['id']))),
                ),
              ),
            const SectionTitle('Meters'),
            for (final m in meters)
              ListTile(
                dense: true,
                title: Text(m['name']),
                subtitle: Text('${humanize(m['kind'])} · ${when(m['last_reading_at'])}'),
                trailing: Text(litres(m['last_reading_l'])),
              ),
          ]),
        );
      },
    );
  }
}

class _ValveButtons extends StatelessWidget {
  const _ValveButtons({required this.meter, required this.name});
  final Map meter;
  final String name;

  Future<void> _send(BuildContext context, String action) async {
    final ok = await confirm(context, '${humanize(action)} valve?', '${humanize(action)} the valve at $name.',
        action: humanize(action), danger: action == 'close');
    if (!ok || !context.mounted) return;
    final res = await guarded(context, () => context.read<Auth>().api.post('/meters/${meter['id']}/valve', {'action': action}));
    if (res != null && context.mounted) toast(context, 'Command sent. Waiting for the controller to confirm.');
  }

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(tooltip: 'Open', icon: const Icon(Icons.play_circle_outline, color: teal), onPressed: () => _send(context, 'open')),
        IconButton(tooltip: 'Close', icon: Icon(Icons.stop_circle_outlined, color: Colors.red.shade700), onPressed: () => _send(context, 'close')),
      ]);
}

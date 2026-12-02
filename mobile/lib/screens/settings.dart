import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth.dart';
import '../format.dart';
import '../widgets.dart';

/// Tariffs, alert levels and supply-control rules. Users are managed in the
/// web back office.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static const _fields = [
    ('Supply control', 'shutoff_after_overdue_days', 'Close supply, days after due date'),
    ('Supply control', 'warning_before_shutoff_days', 'Warn, days before closing'),
    ('Supply control', 'prepaid_low_credit_warning', 'Prepaid low-credit warning (KES)'),
    ('Billing', 'bill_due_days', 'Days to pay a bill'),
    ('Billing', 'late_penalty_percent', 'Late penalty (%)'),
    ('Alerts', 'no_borehole_flow_minutes', 'No borehole flow for (min)'),
    ('Alerts', 'controller_offline_minutes', 'Controller offline after (min)'),
    ('Alerts', 'night_flow_min_litres', 'Night flow alert above (L)'),
    ('Alerts', 'loss_alert_percent', 'Loss alert above (%)'),
  ];

  @override
  Widget build(BuildContext context) {
    final auth = context.read<Auth>();
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: Loader(
        load: () => auth.api.get('/settings'),
        builder: (context, data, reload) {
          final settings = data['settings'] as Map;
          final tariffs = (data['tariffs'] as List).cast<Map>();
          String? group;
          return ListView(padding: const EdgeInsets.all(12), children: [
            SectionTitle('Prices',
                trailing: TextButton.icon(
                    onPressed: () => _newTariff(context, reload), icon: const Icon(Icons.add), label: const Text('New price'))),
            for (final t in tariffs.take(12))
              ListTile(
                dense: true,
                title: Text('${humanize(t['kind'])} · ${t['station']?['name'] ?? 'all stations'}'),
                subtitle: Text('from ${day(t['effective_from'])}${toD(t['fixed_charge']) > 0 ? ' · fixed ${kes(t['fixed_charge'])}/month' : ''}'),
                trailing: Text('${kes(t['unit_price'])} ${t['kind'] == 'jerrican' ? '/ 20 L' : '/ m³'}'),
              ),
            for (final f in _fields) ...[
              if (f.$1 != group) SectionTitle(group = f.$1),
              ListTile(
                dense: true,
                title: Text(f.$3),
                trailing: Text('${settings[f.$2]}', style: const TextStyle(fontWeight: FontWeight.w600)),
                onTap: () => _edit(context, f.$2, f.$3, settings[f.$2], reload),
              ),
            ],
            const SectionTitle('Account'),
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text(auth.user?['name'] ?? ''),
              subtitle: Text('${auth.user?['phone'] ?? auth.user?['email'] ?? ''} · ${auth.role}'),
            ),
            ListTile(leading: const Icon(Icons.lock_outline), title: const Text('Lock now'), onTap: auth.lock),
            ListTile(
              leading: const Icon(Icons.logout),
              title: const Text('Log out'),
              onTap: () async {
                if (await confirm(context, 'Log out?', 'You will need your password to log in again.', action: 'Log out')) {
                  auth.logout();
                }
              },
            ),
          ]);
        },
      ),
    );
  }

  Future<void> _edit(BuildContext context, String key, String label, dynamic value, Future<void> Function() reload) async {
    final c = TextEditingController(text: '$value');
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(label),
        content: TextField(controller: c, keyboardType: TextInputType.number, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Save')),
        ],
      ),
    );
    final n = int.tryParse(c.text.trim());
    if (ok != true || n == null || !context.mounted) return;
    final r = await guarded(context, () => context.read<Auth>().api.put('/settings', {'settings': {key: n}}));
    if (r != null) reload();
  }

  Future<void> _newTariff(BuildContext context, Future<void> Function() reload) async {
    final api = context.read<Auth>().api;
    final stations = ((await guarded(context, () => api.get('/stations')))?['stations'] as List?)?.cast<Map>() ?? [];
    if (!context.mounted) return;

    var kind = 'jerrican';
    String? stationId;
    var from = DateTime.now();
    final price = TextEditingController();
    final fixed = TextEditingController(text: '0');

    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, setState) => AlertDialog(
          title: const Text('New price'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButtonFormField<String>(
                initialValue: kind,
                decoration: const InputDecoration(labelText: 'For'),
                items: const [
                  DropdownMenuItem(value: 'jerrican', child: Text('Jerrican (per 20 L)')),
                  DropdownMenuItem(value: 'truck', child: Text('Truck (per m³)')),
                  DropdownMenuItem(value: 'building', child: Text('Building (per m³)')),
                ],
                onChanged: (v) => setState(() => kind = v!),
              ),
              DropdownButtonFormField<String?>(
                initialValue: stationId,
                decoration: const InputDecoration(labelText: 'Station'),
                items: [
                  const DropdownMenuItem(value: null, child: Text('All stations')),
                  for (final s in stations) DropdownMenuItem(value: s['id'] as String, child: Text(s['name'])),
                ],
                onChanged: (v) => setState(() => stationId = v),
              ),
              TextField(controller: price, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Price (KES)')),
              if (kind == 'building')
                TextField(controller: fixed, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Monthly fixed charge (KES)')),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Takes effect'),
                trailing: Text(day(from.toIso8601String())),
                onTap: () async {
                  final p = await showDatePicker(context: d, initialDate: from, firstDate: DateTime(2024), lastDate: DateTime(2035));
                  if (p != null) setState(() => from = p);
                },
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    final r = await guarded(context, () => api.post('/tariffs', {
          'kind': kind,
          'station_id': stationId,
          'unit_price': price.text.trim(),
          'fixed_charge': fixed.text.trim(),
          'effective_from': from.toIso8601String().substring(0, 10),
        }));
    if (r != null && context.mounted) {
      toast(context, 'Price saved');
      reload();
    }
  }
}

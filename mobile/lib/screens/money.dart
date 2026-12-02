import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth.dart';
import '../format.dart';
import '../widgets.dart';
import 'building.dart';

/// Payments received, unmatched payments to assign, unpaid bills and reminders.
class MoneyScreen extends StatelessWidget {
  const MoneyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Money'),
          bottom: const TabBar(tabs: [Tab(text: 'To review'), Tab(text: 'Payments'), Tab(text: 'Unpaid')]),
        ),
        body: const TabBarView(children: [_Unmatched(), _Payments(), _Unpaid()]),
      ),
    );
  }
}

class _Unmatched extends StatelessWidget {
  const _Unmatched();

  @override
  Widget build(BuildContext context) {
    final api = context.read<Auth>().api;
    return Loader(
      scopes: const ['payments'],
      load: () async => {
        'payments': (await api.get('/payments', query: {'status': 'unmatched'}))['payments'],
        'buildings': (await api.get('/buildings'))['buildings'],
      },
      builder: (context, data, reload) {
        final list = (data['payments'] as List).cast<Map>();
        final buildings = (data['buildings'] as List).cast<Map>();
        if (list.isEmpty) {
          return ListView(children: const [
            Padding(padding: EdgeInsets.all(24), child: Text('Every payment is matched to a building.')),
          ]);
        }
        return ListView(padding: const EdgeInsets.all(12), children: [
          const Padding(
            padding: EdgeInsets.all(4),
            child: Text('The account number typed did not match a building. Tap to choose the right one.'),
          ),
          for (final p in list)
            Card(
              child: ListTile(
                title: Text('${kes(p['amount'])} · ${p['mpesa_code'] ?? ''}'),
                subtitle: Text('${p['payer_name'] ?? ''} ${p['phone'] ?? ''}\nTyped "${p['account_ref'] ?? ''}" · ${when(p['received_at'])}'),
                isThreeLine: true,
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  final b = await showModalBottomSheet<Map>(
                    context: context,
                    builder: (c) => ListView(children: [
                      const ListTile(title: Text('Assign to building', style: TextStyle(fontWeight: FontWeight.w600))),
                      for (final b in buildings)
                        ListTile(title: Text(b['name']), subtitle: Text(b['account_number']), onTap: () => Navigator.pop(c, b)),
                    ]),
                  );
                  if (b == null || !context.mounted) return;
                  final r = await guarded(context, () => api.post('/payments/${p['id']}/assign', {'building_id': b['id']}));
                  if (r != null && context.mounted) {
                    toast(context, 'Assigned to ${b['name']}');
                    reload();
                  }
                },
              ),
            ),
        ]);
      },
    );
  }
}

class _Payments extends StatelessWidget {
  const _Payments();

  @override
  Widget build(BuildContext context) {
    final api = context.read<Auth>().api;
    return Loader(
      scopes: const ['payments'],
      load: () => api.get('/payments', query: {'limit': '200'}),
      builder: (context, data, _) {
        final list = (data['payments'] as List).cast<Map>();
        return ListView.separated(
          itemCount: list.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (_, i) {
            final p = list[i];
            return ListTile(
              title: Text(kes(p['amount'])),
              subtitle: Text('${p['building']?['name'] ?? p['account_ref'] ?? ''} · ${p['mpesa_code'] ?? 'Cash'}'),
              trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(when(p['received_at']), style: const TextStyle(fontSize: 12)),
                StatusChip(p['status']),
              ]),
            );
          },
        );
      },
    );
  }
}

class _Unpaid extends StatelessWidget {
  const _Unpaid();

  @override
  Widget build(BuildContext context) {
    final api = context.read<Auth>().api;
    return Loader(
      scopes: const ['payments'],
      load: () => api.get('/bills', query: {'unpaid': 'true'}),
      builder: (context, data, _) {
        final bills = (data['bills'] as List).cast<Map>();
        return ListView(padding: const EdgeInsets.all(12), children: [
          StatCard('Total unpaid', kes(data['total_unpaid']), bad: toD(data['total_unpaid']) > 0),
          for (final b in bills)
            Card(
              child: ListTile(
                title: Text(b['building']?['name'] ?? ''),
                subtitle: Text('${b['number']} · due ${day(b['due_date'])}'),
                trailing: Text(kes(b['balance']), style: TextStyle(color: Colors.red.shade700, fontWeight: FontWeight.w600)),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => BuildingScreen(id: b['building']['id']))),
              ),
            ),
        ]);
      },
    );
  }
}

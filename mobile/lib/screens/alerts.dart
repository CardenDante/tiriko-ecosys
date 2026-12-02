import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth.dart';
import '../format.dart';
import '../widgets.dart';

class AlertsScreen extends StatelessWidget {
  const AlertsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = context.read<Auth>().api;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(title: const Text('Alerts'), bottom: const TabBar(tabs: [Tab(text: 'Open'), Tab(text: 'All')])),
        body: TabBarView(children: [
          for (final status in ['open', null])
            Loader(
              scopes: const ['alerts'],
              load: () => api.get('/alerts', query: {'status': ?status}),
              builder: (context, data, reload) {
                final list = (data['alerts'] as List).cast<Map>();
                if (list.isEmpty) return ListView(children: const [Padding(padding: EdgeInsets.all(24), child: Text('No alerts.'))]);
                return ListView(padding: const EdgeInsets.all(8), children: [for (final a in list) AlertTile(a, onChanged: reload)]);
              },
            ),
        ]),
      ),
    );
  }
}

class AlertTile extends StatelessWidget {
  const AlertTile(this.alert, {super.key, required this.onChanged});
  final Map alert;
  final Future<void> Function() onChanged;

  @override
  Widget build(BuildContext context) {
    final a = alert;
    final critical = a['severity'] == 'critical';
    return Card(
      child: ListTile(
        leading: Icon(critical ? Icons.error : Icons.warning_amber, color: critical ? Colors.red.shade700 : Colors.orange.shade800),
        title: Text(a['message']),
        subtitle: Text('${humanize(a['kind'])} · ${a['station']?['name'] ?? ''} · ${when(a['inserted_at'])}'),
        trailing: a['status'] == 'resolved'
            ? const StatusChip('resolved')
            : PopupMenuButton<String>(
                onSelected: (s) async {
                  await guarded(context, () => context.read<Auth>().api.patch('/alerts/${a['id']}', {'status': s}));
                  onChanged();
                },
                itemBuilder: (_) => [
                  if (a['status'] == 'open') const PopupMenuItem(value: 'acknowledged', child: Text('Acknowledge')),
                  const PopupMenuItem(value: 'resolved', child: Text('Resolve')),
                ],
              ),
      ),
    );
  }
}

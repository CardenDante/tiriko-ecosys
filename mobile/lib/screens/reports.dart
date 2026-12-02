import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../auth.dart';
import '../format.dart';
import '../widgets.dart';

/// Monthly summary: water in, sold, losses per station; money and bills.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});
  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);

  @override
  Widget build(BuildContext context) {
    final api = context.read<Auth>().api;
    final key = DateFormat('yyyy-MM').format(month);
    final now = DateTime.now();
    final isCurrent = month.year == now.year && month.month == now.month;

    return Scaffold(
      appBar: AppBar(title: const Text('Reports')),
      body: Column(children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(icon: const Icon(Icons.chevron_left), onPressed: () => setState(() => month = DateTime(month.year, month.month - 1))),
          Text(DateFormat('MMMM yyyy').format(month), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
          IconButton(
              icon: const Icon(Icons.chevron_right),
              onPressed: isCurrent ? null : () => setState(() => month = DateTime(month.year, month.month + 1))),
        ]),
        Expanded(
          child: Loader(
            key: ValueKey(key),
            load: () => api.get('/reports/monthly', query: {'month': key}),
            builder: (context, r, _) {
              final bills = r['bills'] as Map;
              final stations = (r['stations'] as List).cast<Map>();
              return ListView(padding: const EdgeInsets.all(12), children: [
                StatGrid([
                  StatCard('Collected', kes(r['collected'])),
                  StatCard('Billed', kes(bills['billed']), hint: '${bills['count']} bills, ${kes(bills['paid'])} paid'),
                ]),
                for (final s in stations) ...[
                  SectionTitle(s['station']['name']),
                  Card(
                    child: Column(children: [
                      _row(s['station']['kind'] == 'main' ? 'Pumped from borehole' : 'Received', litres(s['inflow_l'])),
                      _row('Jerricans', litres(s['jerrican_l'])),
                      _row('Trucks', litres(s['truck_l'])),
                      _row('Buildings', litres(s['building_l'])),
                      if (s['station']['kind'] == 'main') _row('Sent to stations', litres(toD(s['out_l']) - toD(s['sold_l']))),
                      _row('Losses', '${litres(s['loss_l'])} (${pct(s['loss_pct'])})', bad: toD(s['loss_pct']) > 10),
                    ]),
                  ),
                ],
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text('Excel exports are in the web back office.', style: TextStyle(fontSize: 12)),
                ),
              ]);
            },
          ),
        ),
      ]),
    );
  }

  Widget _row(String label, String value, {bool bad = false}) => ListTile(
        dense: true,
        title: Text(label),
        trailing: Text(value, style: TextStyle(fontWeight: FontWeight.w600, color: bad ? Colors.red.shade700 : null)),
      );
}

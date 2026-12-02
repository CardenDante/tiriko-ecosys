import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../auth.dart';
import '../format.dart';
import '../widgets.dart';

/// A building: balance, supply valve, daily use, bills and payments.
class BuildingScreen extends StatelessWidget {
  const BuildingScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) {
    final auth = context.read<Auth>();
    return Loader(
      scopes: const ['station:', 'payments'],
      load: () => auth.api.get('/buildings/$id'),
      builder: (context, data, reload) {
        final b = data['building'] as Map;
        final bills = (data['bills'] as List).cast<Map>();
        final payments = (data['payments'] as List).cast<Map>();
        final use = (data['daily_use'] as List).cast<Map>();
        final actions = (data['valve_actions'] as List).cast<Map>();
        final prepaid = b['billing_mode'] == 'prepaid';
        final closed = b['supply_state'] == 'closed';

        return Scaffold(
          appBar: AppBar(title: Text(b['name'])),
          body: ListView(padding: const EdgeInsets.all(12), children: [
            StatGrid([
              prepaid
                  ? StatCard('Credit', kes(b['credit_balance']), bad: toD(b['credit_balance']) <= 0)
                  : StatCard('Owes', kes(b['balance']), bad: toD(b['balance']) > 0),
              StatCard('Supply', closed ? 'Closed' : 'Open', bad: closed, hint: b['auto_shutoff'] == true ? 'auto shut-off on' : 'never auto-closed'),
            ]),
            Card(
              child: Column(children: [
                ListTile(dense: true, title: const Text('Account number'), trailing: Text(b['account_number'])),
                ListTile(dense: true, title: const Text('Contact'), trailing: Text('${b['contact_person'] ?? ''} ${b['phone'] ?? ''}')),
                ListTile(dense: true, title: const Text('Billing'), trailing: Text(prepaid ? 'Prepaid credit' : 'Monthly bill')),
              ]),
            ),
            if (auth.isOwner)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Wrap(spacing: 8, runSpacing: 8, children: [
                  FilledButton.icon(
                    style: closed ? null : FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
                    icon: Icon(closed ? Icons.play_arrow : Icons.stop),
                    label: Text(closed ? 'Open supply' : 'Close supply'),
                    onPressed: () => _supply(context, b, closed ? 'open' : 'close', reload),
                  ),
                  OutlinedButton.icon(icon: const Icon(Icons.payments_outlined), label: const Text('Cash payment'),
                      onPressed: () => _cash(context, b, reload)),
                  if (!prepaid && toD(b['balance']) > 0)
                    OutlinedButton.icon(icon: const Icon(Icons.sms_outlined), label: const Text('Send reminder'),
                        onPressed: () async {
                          final r = await guarded(context, () => auth.api.post('/buildings/$id/remind'));
                          if (r != null && context.mounted) toast(context, r['sent'] == true ? 'Reminder sent' : 'Nothing to remind');
                        }),
                ]),
              ),
            const SectionTitle('Daily use (30 days)'),
            SizedBox(height: 180, child: use.isEmpty ? const Center(child: Text('No readings yet')) : _UseChart(use)),
            if (!prepaid) const SectionTitle('Bills'),
            for (final bill in bills)
              ListTile(
                dense: true,
                title: Text('${DateFormat('MMM yyyy').format(DateTime.parse(bill['period_start']))} · ${litres(bill['volume_l'])}'),
                subtitle: Text('Due ${day(bill['due_date'])}'),
                trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(kes(bill['amount'])),
                  StatusChip(bill['status']),
                ]),
              ),
            const SectionTitle('Payments'),
            if (payments.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('No payments yet.')),
            for (final p in payments)
              ListTile(dense: true, title: Text(kes(p['amount'])), subtitle: Text('${p['mpesa_code'] ?? 'Cash'} · ${when(p['received_at'])}')),
            const SectionTitle('Valve history'),
            for (final a in actions)
              ListTile(
                dense: true,
                title: Text('${humanize(a['action'])} — ${a['reason']}'),
                subtitle: Text('${when(a['inserted_at'])} · ${a['requested_by']?['name'] ?? 'automatic'}'),
                trailing: StatusChip(a['status']),
              ),
          ]),
        );
      },
    );
  }

  Future<void> _supply(BuildContext context, Map b, String action, Future<void> Function() reload) async {
    final ok = await confirm(context, action == 'close' ? 'Close the supply?' : 'Open the supply?',
        '${b['name']} will ${action == 'close' ? 'stop' : 'start'} receiving water. This is logged with your name.',
        action: humanize(action), danger: action == 'close');
    if (!ok || !context.mounted) return;
    final r = await guarded(context, () => context.read<Auth>().api.post('/buildings/${b['id']}/supply', {'action': action}));
    if (r != null && context.mounted) {
      toast(context, 'Command sent. Waiting for the controller to confirm.');
      reload();
    }
  }

  Future<void> _cash(BuildContext context, Map b, Future<void> Function() reload) async {
    final amount = TextEditingController();
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Cash from ${b['name']}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Amount (KES)')),
          TextField(controller: note, decoration: const InputDecoration(labelText: 'Note (optional)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Record')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final r = await guarded(context,
        () => context.read<Auth>().api.post('/buildings/${b['id']}/cash', {'amount': amount.text.trim(), 'note': note.text}));
    if (r != null && context.mounted) {
      toast(context, 'Payment recorded. A receipt is sent by SMS.');
      reload();
    }
  }
}

class _UseChart extends StatelessWidget {
  const _UseChart(this.points);
  final List<Map> points;

  @override
  Widget build(BuildContext context) {
    return BarChart(BarChartData(
      gridData: const FlGridData(show: false),
      borderData: FlBorderData(show: false),
      titlesData: FlTitlesData(
        topTitles: const AxisTitles(),
        rightTitles: const AxisTitles(),
        leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 44)),
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            interval: 7,
            getTitlesWidget: (v, _) {
              final i = v.toInt();
              if (i < 0 || i >= points.length) return const SizedBox();
              return Text(DateFormat('d/M').format(parseTime(points[i]['at'])!), style: const TextStyle(fontSize: 10));
            },
          ),
        ),
      ),
      barGroups: [
        for (var i = 0; i < points.length; i++)
          BarChartGroupData(x: i, barRods: [BarChartRodData(toY: toD(points[i]['litres']), color: teal, width: 6)]),
      ],
    ));
  }
}

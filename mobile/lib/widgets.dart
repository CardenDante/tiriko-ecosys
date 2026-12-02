import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'api.dart';
import 'live.dart';

const teal = Color(0xFF05927F);
const navy = Color(0xFF0A2550);

class StatCard extends StatelessWidget {
  const StatCard(this.label, this.value, {super.key, this.hint, this.bad = false, this.onTap});
  final String label;
  final String value;
  final String? hint;
  final bool bad;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label.toUpperCase(),
                style: TextStyle(fontSize: 11, letterSpacing: .6, color: navy.withValues(alpha: .6))),
            const SizedBox(height: 6),
            Text(value,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: bad ? Colors.red.shade700 : navy)),
            if (hint != null) Text(hint!, style: TextStyle(fontSize: 12, color: navy.withValues(alpha: .6))),
          ]),
        ),
      ),
    );
  }
}

class StatGrid extends StatelessWidget {
  const StatGrid(this.children, {super.key});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      crossAxisCount: 2,
      childAspectRatio: 1.9,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 4,
      crossAxisSpacing: 4,
      children: children,
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
        child: Row(children: [
          Expanded(child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16, color: navy))),
          ?trailing,
        ]),
      );
}

class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});
  final String status;

  @override
  Widget build(BuildContext context) {
    final good = ['paid', 'matched', 'confirmed', 'resolved', 'open', 'online', 'completed'].contains(status);
    final bad = ['unpaid', 'unmatched', 'failed', 'critical', 'closed', 'offline'].contains(status);
    final color = good ? teal : (bad ? Colors.red.shade700 : Colors.orange.shade800);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(20)),
      child: Text(status, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }
}

/// Loads data, shows a spinner / error with retry, supports pull-to-refresh,
/// and reloads when the server says something in `scopes` changed.
class Loader extends StatefulWidget {
  const Loader({super.key, required this.load, required this.builder, this.scopes = const []});
  final Future<Json> Function() load;
  final Widget Function(BuildContext, Json, Future<void> Function() reload) builder;
  final List<String> scopes;

  @override
  State<Loader> createState() => _LoaderState();
}

class _LoaderState extends State<Loader> {
  Json? data;
  Object? error;
  StreamSubscription? _sub;

  @override
  void initState() {
    super.initState();
    _reload();
    if (widget.scopes.isNotEmpty) {
      _sub = context.read<Live>().changes.listen((scope) {
        if (widget.scopes.any((s) => s == '*' || scope.startsWith(s))) _reload();
      });
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _reload() async {
    try {
      final d = await widget.load();
      if (mounted) {
        setState(() {
          data = d;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (data == null && error == null) return const Center(child: CircularProgressIndicator());
    if (data == null) {
      return Center(
          child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('$error', textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton(onPressed: _reload, child: const Text('Try again')),
        ]),
      ));
    }
    return RefreshIndicator(onRefresh: _reload, child: widget.builder(context, data!, _reload));
  }
}

Future<bool> confirm(BuildContext context, String title, String message, {String action = 'Yes', bool danger = false}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: Colors.red.shade700) : null,
          onPressed: () => Navigator.pop(c, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return ok ?? false;
}

void toast(BuildContext context, String msg) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

/// Runs an API call, shows its error as a message, returns null on failure.
Future<T?> guarded<T>(BuildContext context, Future<T> Function() f) async {
  try {
    return await f();
  } on ApiException catch (e) {
    if (context.mounted) toast(context, e.message);
  } catch (e) {
    if (context.mounted) toast(context, 'Something went wrong: $e');
  }
  return null;
}

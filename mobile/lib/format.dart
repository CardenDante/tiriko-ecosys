import 'package:intl/intl.dart';

final _num = NumberFormat.decimalPattern('en');

double toD(dynamic v) => v == null ? 0 : (v is num ? v.toDouble() : double.tryParse(v.toString()) ?? 0);

String kes(dynamic v) => 'KES ${_num.format(toD(v).round())}';

String litres(dynamic v) {
  if (v == null) return '—';
  final l = toD(v);
  if (l.abs() >= 10000) return '${(l / 1000).toStringAsFixed(1)} m³';
  return '${_num.format(l.round())} L';
}

String pct(dynamic v) => v == null ? '—' : '${toD(v).toStringAsFixed(1)}%';

DateTime? parseTime(dynamic v) => v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

String when(dynamic v) {
  final t = parseTime(v);
  return t == null ? '—' : DateFormat('d MMM, HH:mm').format(t);
}

String day(dynamic v) {
  final t = parseTime(v);
  return t == null ? '—' : DateFormat('d MMM yyyy').format(t);
}

String humanize(String s) => s.isEmpty ? s : (s[0].toUpperCase() + s.substring(1)).replaceAll('_', ' ');

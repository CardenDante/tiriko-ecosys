/// Server address. Override at build time:
///   flutter run --dart-define=API_URL=http://10.0.2.2:4000
const apiUrl = String.fromEnvironment('API_URL', defaultValue: 'https://tiriko.goramaber.com');

String get socketUrl {
  final u = Uri.parse(apiUrl);
  final scheme = u.scheme == 'https' ? 'wss' : 'ws';
  return '$scheme://${u.authority}/socket/websocket';
}

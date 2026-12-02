import 'dart:async';

import 'package:phoenix_socket/phoenix_socket.dart';

import 'api.dart';
import 'config.dart';

/// Live updates from the server over Phoenix Channels.
/// `changes` emits a scope (`station:ID`, `payments`, `alerts`) whenever
/// something the screens show has changed; `alerts` emits new alerts.
class Live {
  Live(this.api);
  final ApiClient api;

  PhoenixSocket? _socket;
  StreamSubscription? _sub;
  final _changes = StreamController<String>.broadcast();
  final _alerts = StreamController<Json>.broadcast();

  Stream<String> get changes => _changes.stream;
  Stream<Json> get alerts => _alerts.stream;

  Future<void> connect() async {
    if (_socket != null) return;
    final socket = PhoenixSocket(socketUrl,
        socketOptions: PhoenixSocketOptions(dynamicParams: () async {
          if (api.accessToken == null) await api.refresh();
          return {'token': api.accessToken ?? ''};
        }));
    _socket = socket;
    await socket.connect();
    final channel = socket.addChannel(topic: 'live');
    _sub = channel.messages.listen((m) {
      final payload = m.payload;
      if (m.event.value == 'changed' && payload is Map) {
        _changes.add(payload['scope'].toString());
      } else if (m.event.value == 'alert' && payload is Map) {
        _alerts.add(Map<String, dynamic>.from(payload));
      }
    });
    channel.join();
  }

  void disconnect() {
    _sub?.cancel();
    _socket?.dispose();
    _socket = null;
  }
}

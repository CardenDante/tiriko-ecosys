import 'dart:convert';

import 'package:http/http.dart' as http;

import 'config.dart';

typedef Json = Map<String, dynamic>;

class ApiException implements Exception {
  ApiException(this.status, this.message);
  final int status;
  final String message;
  @override
  String toString() => message;
}

/// Talks to the Tiriko server. Keeps the short-lived access token in memory
/// and renews it with the refresh token when it expires.
class ApiClient {
  ApiClient({required this.loadRefreshToken, required this.saveRefreshToken, required this.onSessionExpired});

  final Future<String?> Function() loadRefreshToken;
  final Future<void> Function(String token) saveRefreshToken;
  final void Function() onSessionExpired;

  String? accessToken;
  Future<bool>? _refreshing;
  final _http = http.Client();

  Uri _uri(String path, [Map<String, String>? query]) =>
      Uri.parse('$apiUrl/api$path').replace(queryParameters: (query == null || query.isEmpty) ? null : query);

  Future<Json> login(String identifier, String password) async {
    final res = await _http.post(_uri('/auth/login'),
        headers: {'content-type': 'application/json'}, body: jsonEncode({'identifier': identifier, 'password': password}));
    if (res.statusCode == 401) throw ApiException(401, 'Wrong phone/email or password');
    final body = _decode(res);
    await _store(body);
    return body;
  }

  /// Uses the stored refresh token to get a new access token.
  Future<bool> refresh() {
    return _refreshing ??= () async {
      try {
        final rt = await loadRefreshToken();
        if (rt == null) return false;
        final res = await _http.post(_uri('/auth/refresh'),
            headers: {'content-type': 'application/json'}, body: jsonEncode({'refresh_token': rt}));
        if (res.statusCode != 200) return false;
        await _store(jsonDecode(res.body) as Json);
        return true;
      } finally {
        _refreshing = null;
      }
    }();
  }

  Future<void> logout() async {
    final rt = await loadRefreshToken();
    accessToken = null;
    try {
      await _http.post(_uri('/auth/logout'),
          headers: {'content-type': 'application/json'}, body: jsonEncode({'refresh_token': rt}));
    } catch (_) {}
  }

  Future<void> _store(Json body) async {
    accessToken = body['access_token'] as String?;
    final rt = body['refresh_token'] as String?;
    if (rt != null) await saveRefreshToken(rt);
  }

  Future<Json> get(String path, {Map<String, String>? query}) => _send('GET', path, query: query);
  Future<Json> post(String path, [Object? body]) => _send('POST', path, body: body);
  Future<Json> put(String path, [Object? body]) => _send('PUT', path, body: body);
  Future<Json> patch(String path, [Object? body]) => _send('PATCH', path, body: body);

  Future<Json> _send(String method, String path, {Map<String, String>? query, Object? body, bool retried = false}) async {
    if (accessToken == null && !await refresh()) {
      onSessionExpired();
      throw ApiException(401, 'Please log in again');
    }

    final req = http.Request(method, _uri(path, query))
      ..headers['authorization'] = 'Bearer $accessToken'
      ..headers['accept'] = 'application/json';
    if (body != null) {
      req.headers['content-type'] = 'application/json';
      req.body = jsonEncode(body);
    }

    final http.Response res;
    try {
      res = await http.Response.fromStream(await _http.send(req).timeout(const Duration(seconds: 20)));
    } catch (_) {
      throw ApiException(0, 'No connection to the server. Check your internet.');
    }

    if (res.statusCode == 401 && !retried) {
      accessToken = null;
      if (await refresh()) return _send(method, path, query: query, body: body, retried: true);
      onSessionExpired();
      throw ApiException(401, 'Please log in again');
    }
    return _decode(res);
  }

  Json _decode(http.Response res) {
    Json body;
    try {
      body = res.body.isEmpty ? <String, dynamic>{} : jsonDecode(res.body) as Json;
    } catch (_) {
      throw ApiException(res.statusCode, 'Unexpected answer from the server (${res.statusCode})');
    }
    if (res.statusCode >= 400) {
      final msg = switch (res.statusCode) {
        403 => 'You are not allowed to do this',
        404 => 'Not found',
        _ => body['errors'] != null ? _errors(body['errors']) : (body['error']?.toString() ?? 'Error ${res.statusCode}'),
      };
      throw ApiException(res.statusCode, msg);
    }
    return body;
  }

  String _errors(dynamic errors) => errors is Map
      ? errors.entries.map((e) => '${e.key.toString().replaceAll('_', ' ')} ${(e.value as List).join(', ')}').join('\n')
      : errors.toString();
}

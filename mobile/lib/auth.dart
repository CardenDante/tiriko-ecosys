import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

import 'api.dart';

enum AuthStatus { starting, loggedOut, needsPin, locked, ready }

/// Login, and the PIN / fingerprint lock.
///
/// The server's refresh token lives in the phone's secure storage. Opening the
/// app needs the PIN (or fingerprint) before that token is used, so a lost
/// phone does not give access. Five wrong PINs log the user out.
class Auth extends ChangeNotifier {
  Auth() {
    api = ApiClient(
      loadRefreshToken: () => _storage.read(key: _kRefresh),
      saveRefreshToken: (t) => _storage.write(key: _kRefresh, value: t),
      onSessionExpired: () => logout(),
    );
  }

  static const _kRefresh = 'refresh_token';
  static const _kPinHash = 'pin_hash';
  static const _kPinSalt = 'pin_salt';
  static const _kUser = 'user';
  static const _kBiometric = 'biometric';
  static const maxPinTries = 5;

  final _storage = const FlutterSecureStorage();
  final _localAuth = LocalAuthentication();
  late final ApiClient api;

  AuthStatus status = AuthStatus.starting;
  Json? user;
  int pinTriesLeft = maxPinTries;
  bool biometricEnabled = false;

  String get role => user?['role'] as String? ?? '';
  bool get isOwner => role == 'owner' || role == 'admin';

  Future<void> start() async {
    final rt = await _storage.read(key: _kRefresh);
    final u = await _storage.read(key: _kUser);
    biometricEnabled = await _storage.read(key: _kBiometric) == 'true';
    if (rt == null || u == null) {
      status = AuthStatus.loggedOut;
    } else {
      user = jsonDecode(u) as Json;
      status = await _storage.read(key: _kPinHash) == null ? AuthStatus.needsPin : AuthStatus.locked;
    }
    notifyListeners();
  }

  Future<void> login(String identifier, String password) async {
    final body = await api.login(identifier.trim(), password);
    user = body['user'] as Json;
    await _storage.write(key: _kUser, value: jsonEncode(user));
    status = AuthStatus.needsPin;
    notifyListeners();
  }

  Future<bool> get canUseBiometrics async {
    try {
      return await _localAuth.canCheckBiometrics && await _localAuth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  Future<void> setPin(String pin, {required bool useBiometric}) async {
    final salt = base64Encode(List<int>.generate(16, (_) => Random.secure().nextInt(256)));
    await _storage.write(key: _kPinSalt, value: salt);
    await _storage.write(key: _kPinHash, value: _hash(salt, pin));
    await _storage.write(key: _kBiometric, value: useBiometric.toString());
    biometricEnabled = useBiometric;
    pinTriesLeft = maxPinTries;
    status = AuthStatus.ready;
    notifyListeners();
  }

  Future<bool> unlockWithPin(String pin) async {
    final salt = await _storage.read(key: _kPinSalt) ?? '';
    if (_hash(salt, pin) == await _storage.read(key: _kPinHash)) return _unlocked();
    pinTriesLeft--;
    if (pinTriesLeft <= 0) {
      await logout();
    } else {
      notifyListeners();
    }
    return false;
  }

  Future<bool> unlockWithBiometric() async {
    if (!biometricEnabled) return false;
    try {
      final ok = await _localAuth.authenticate(localizedReason: 'Unlock Tiriko', biometricOnly: true);
      return ok ? _unlocked() : false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _unlocked() async {
    // Get a fresh access token; the server may have disabled the account.
    if (!await api.refresh()) {
      await logout();
      return false;
    }
    pinTriesLeft = maxPinTries;
    status = AuthStatus.ready;
    notifyListeners();
    return true;
  }

  void lock() {
    if (status != AuthStatus.ready) return;
    api.accessToken = null;
    status = AuthStatus.locked;
    notifyListeners();
  }

  Future<void> logout() async {
    if (status == AuthStatus.loggedOut) return;
    await api.logout();
    for (final k in [_kRefresh, _kPinHash, _kPinSalt, _kUser, _kBiometric]) {
      await _storage.delete(key: k);
    }
    user = null;
    status = AuthStatus.loggedOut;
    notifyListeners();
  }

  String _hash(String salt, String pin) => sha256.convert(utf8.encode('$salt:$pin')).toString();
}

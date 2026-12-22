import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

enum Role { owner, staff }

abstract interface class LockStore {
  Future<String?> read();
  Future<void> write(String value);
}

class SecureLockStore implements LockStore {
  final FlutterSecureStorage storage;
  const SecureLockStore([
    this.storage = const FlutterSecureStorage(
      aOptions: AndroidOptions(resetOnError: false),
    ),
  ]);
  static const key = 'lock_v1';
  @override
  Future<String?> read() => storage.read(key: key);
  @override
  Future<void> write(String value) => storage.write(key: key, value: value);
}

abstract interface class PinHasher {
  Future<String> create(String pin);
  Future<bool> verify(String pin, String record);
}

class AndroidPinHasher implements PinHasher {
  static const channel = MethodChannel('kitchenledger/pin');
  @override
  Future<String> create(String pin) async =>
      (await channel.invokeMethod<String>('create', {'pin': pin}))!;
  @override
  Future<bool> verify(String pin, String record) async => (await channel
      .invokeMethod<bool>('verify', {'pin': pin, 'record': record}))!;
}

class LockController extends ChangeNotifier {
  LockController(this.store, this.hasher, {DateTime Function()? clock})
    : clock = clock ?? DateTime.now;
  final LockStore store;
  final PinHasher hasher;
  final DateTime Function() clock;
  Map<String, dynamic>? _record;
  Role? role;
  bool ready = false;
  bool busy = false;
  bool failed = false;
  bool externalActivity = false;
  int _session = 0;
  String? message;
  bool get configured => _record != null;
  bool get biometricEnabled => _record?['biometric'] == true;
  int get waitSeconds {
    final until = _record?['until'] as int? ?? 0;
    final ms = until - clock().millisecondsSinceEpoch;
    return ms <= 0 ? 0 : (ms + 999) ~/ 1000;
  }

  Future<void> load() async {
    try {
      final raw = await store.read();
      if (raw != null) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        if (decoded['version'] != 1 ||
            decoded['owner'] is! String ||
            decoded['staff'] is! String ||
            decoded['attempts'] is! int ||
            decoded['until'] is! int) {
          throw const FormatException();
        }
        _record = decoded;
      }
      ready = true;
    } catch (_) {
      failed = true;
      message = 'Secure storage could not be opened. Restart the app or contact your device administrator.';
      ready = true;
    }
    notifyListeners();
  }

  static bool validPin(String pin) => RegExp(r'^[0-9]{6,12}$').hasMatch(pin);
  Future<void> _save(Map<String, dynamic> record) async {
    await store.write(jsonEncode(record));
    _record = record;
  }

  Future<bool> setup(String owner, String staff) async {
    if (busy || configured || failed) return false;
    if (!validPin(owner) || !validPin(staff) || owner == staff) {
      message = 'Use two different PINs, each with 6 to 12 digits.';
      notifyListeners();
      return false;
    }
    busy = true;
    final session = _session;
    notifyListeners();
    try {
      final record = <String, dynamic>{
        'version': 1,
        'owner': await hasher.create(owner),
        'staff': await hasher.create(staff),
        'attempts': 0,
        'until': 0,
        'biometric': false,
      };
      await _save(record);
      if (session != _session) return false;
      role = Role.owner;
      message = null;
      return true;
    } catch (_) {
      message = 'Could not save the PINs securely. Please try again.';
      return false;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<bool> unlock(Role selected, String pin) async {
    if (busy || !configured || waitSeconds > 0 || !validPin(pin)) return false;
    busy = true;
    final session = _session;
    notifyListeners();
    try {
      final ok = await hasher.verify(pin, _record![selected.name] as String);
      if (ok) {
        await _save({..._record!, 'attempts': 0, 'until': 0});
        if (session != _session) return false;
        role = selected;
        message = null;
        return true;
      }
      final attempts = (_record!['attempts'] as int) + 1;
      final delay = attempts < 5 ? 0 : (attempts - 4).clamp(1, 5) * 30;
      await _save({
        ..._record!,
        'attempts': attempts,
        'until': clock().millisecondsSinceEpoch + delay * 1000,
      });
      message = delay > 0
          ? 'Too many attempts. Please wait before trying again.'
          : 'Incorrect PIN.';
      return false;
    } catch (_) {
      message = 'Could not unlock securely. Please try again.';
      return false;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<bool> biometric({required bool enable}) async {
    if (busy || waitSeconds > 0 || !configured) return false;
    if (enable && role == Role.owner && biometricEnabled) return false;
    if (!enable && role == Role.owner) {
      busy = true;
      notifyListeners();
      try {
        await _save({..._record!, 'biometric': false});
        return true;
      } catch (_) {
        message = 'Could not update biometric unlock.';
        return false;
      } finally {
        busy = false;
        notifyListeners();
      }
    }
    if (enable ? role != Role.owner : !biometricEnabled || role != null)
      return false;
    busy = true;
    final session = _session;
    notifyListeners();
    try {
      final ok = await LocalAuthentication().authenticate(
        localizedReason: enable
            ? 'Enable owner biometric unlock'
            : 'Unlock owner access',
        biometricOnly: true,
      );
      if (!ok) return false;
      await _save({..._record!, 'biometric': true, 'attempts': 0, 'until': 0});
      if (session != _session) return false;
      if (!enable) role = Role.owner;
      message = null;
      return true;
    } catch (_) {
      message = 'Biometric unlock is unavailable. Use your owner PIN.';
      return false;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  void lock() {
    _session++;
    role = null;
    message = null;
    notifyListeners();
  }

  Future<bool> changePin(
    Role target,
    String currentOwner,
    String replacement,
  ) async {
    if (role != Role.owner ||
        busy ||
        !validPin(currentOwner) ||
        !validPin(replacement))
      return false;
    busy = true;
    final session = _session;
    notifyListeners();
    try {
      if (!await hasher.verify(currentOwner, _record!['owner'] as String))
        return false;
      final other = target == Role.owner ? 'staff' : 'owner';
      if (await hasher.verify(replacement, _record![other] as String))
        return false;
      final hash = await hasher.create(replacement);
      if (session != _session || role != Role.owner) return false;
      await _save({..._record!, target.name: hash});
      return true;
    } catch (_) {
      return false;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  void tick() => notifyListeners();
}

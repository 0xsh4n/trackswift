import 'dart:math';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SecureSessionStorage extends LocalStorage {
  const SecureSessionStorage();
  static const storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
  );
  static const key = 'trackswift_cloud_session';
  @override
  Future<void> initialize() async {}
  @override
  Future<bool> hasAccessToken() => storage.containsKey(key: key);
  @override
  Future<String?> accessToken() => storage.read(key: key);
  @override
  Future<void> removePersistedSession() => storage.delete(key: key);
  @override
  Future<void> persistSession(String value) =>
      storage.write(key: key, value: value);
}

const permissionNames = [
  'sell',
  'expenses',
  'manage_catalog',
  'reports',
  'close',
  'void_all',
  'manage_members',
  'audit',
  'settings',
];
const roleDefaults = <String, List<String>>{
  'owner': permissionNames,
  'manager': [
    'sell',
    'expenses',
    'manage_catalog',
    'reports',
    'close',
    'void_all',
  ],
  'staff': ['sell', 'expenses'],
};

String requestUuid() {
  final r = Random.secure();
  final b = List.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 15) | 64;
  b[8] = (b[8] & 63) | 128;
  final h = b.map((n) => n.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

class CloudApi {
  CloudApi(this.client);
  final SupabaseClient client;
  Future<Map<String, dynamic>?> membership() async {
    final id = client.auth.currentUser?.id;
    if (id == null) return null;
    final row = await client
        .from('members')
        .select()
        .eq('user_id', id)
        .maybeSingle();
    return row != null && row['active'] == true ? row : null;
  }

  Future<bool> accept() async => await client.rpc<bool>('accept_invite');
  Future<List<Map<String, dynamic>>> list(String table, {String? order}) async {
    final query = client.from(table).select();
    final result = order == null
        ? await query
        : await query.order(order, ascending: false);
    return result;
  }

  Future<void> rpc(String name, Map<String, dynamic> params) async {
    await client.rpc<dynamic>(name, params: params);
  }

  Future<void> invite(String email, String role, List<String> perms) async {
    final response = await client.functions.invoke(
      'invite',
      body: {'email': email, 'role': role, 'permissions': perms},
    );
    if (response.status != 200)
      throw StateError(
        'Invitation could not be sent. Check the email and mail configuration.',
      );
  }

  String get pendingKey => 'trackswift_pending_${client.auth.currentUser!.id}';
  Future<String?> readPending() =>
      SecureSessionStorage.storage.read(key: pendingKey);
  Future<void> writePending(Map<String, dynamic> value) => SecureSessionStorage
      .storage
      .write(key: pendingKey, value: jsonEncode(value));
  Future<void> clearPending() =>
      SecureSessionStorage.storage.delete(key: pendingKey);

  Future<void> sale(
    Map<String, int> cart,
    String payment,
    String requestId,
    Map<String, int> prices,
  ) => rpc('record_sale', {
    'request_id': requestId,
    'pay': payment,
    'cart': [
      for (final e in cart.entries)
        {'id': e.key, 'qty': e.value, 'price': prices[e.key]},
    ],
  });
}

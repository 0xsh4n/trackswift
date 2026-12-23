import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenledger/main.dart';
import 'package:kitchenledger/cloud/cloud_api.dart';

void main() {
  test('only accepts a hosted project and a public key', () {
    const url = 'https://example123.supabase.co';
    const key = 'sb_publishable_example1234567890';
    expect(validCloudConfig(url, key), isTrue);
    expect(validCloudConfig('http://example123.supabase.co', key), isFalse);
    expect(
      validCloudConfig('https://example123.supabase.co/other', key),
      isFalse,
    );
    expect(validCloudConfig(url, 'sb_secret_example1234567890'), isFalse);
    expect(validCloudConfig(url, ''), isFalse);
    expect(validCloudConfig('http://10.0.2.2:54321', key), isFalse);
    expect(
      validCloudConfig('http://10.0.2.2:54321', key, allowLocal: true),
      isTrue,
    );
    expect(
      validCloudConfig('http://example.com:54321', key, allowLocal: true),
      isFalse,
    );
  });

  test('sale request IDs are random UUID version 4 values', () {
    final ids = List.generate(50, (_) => requestUuid());
    final pattern = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    );
    expect(ids.toSet().length, ids.length);
    expect(ids.every(pattern.hasMatch), isTrue);
  });
}

// Flutter SDK material API remains in use until a dependency change is approved.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenledger/security/lock_controller.dart';
import 'package:kitchenledger/ui/lock_screen.dart';

class MemoryStore implements LockStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String value) async => this.value = value;
}

class FakeHasher implements PinHasher {
  @override
  Future<String> create(String pin) async => 'test:$pin';
  @override
  Future<bool> verify(String pin, String record) async => record == 'test:$pin';
}

void main() {
  late MemoryStore store;
  late LockController lock;
  late DateTime now;
  setUp(() {
    store = MemoryStore();
    now = DateTime.utc(2026);
    lock = LockController(store, FakeHasher(), clock: () => now);
  });
  test('requires distinct valid PINs and locks after setup', () async {
    await lock.load();
    expect(await lock.setup('12345', '654321'), isFalse);
    expect(await lock.setup('123456', '123456'), isFalse);
    expect(await lock.setup('123456', '654321'), isTrue);
    expect(lock.role, Role.owner);
    lock.lock();
    expect(await lock.unlock(Role.staff, '654321'), isTrue);
    expect(lock.role, Role.staff);
  });
  test('lockout survives reload and expires', () async {
    await lock.load();
    await lock.setup('123456', '654321');
    lock.lock();
    for (var i = 0; i < 5; i++) {
      expect(await lock.unlock(Role.owner, '999999'), isFalse);
    }
    final reloaded = LockController(store, FakeHasher(), clock: () => now);
    await reloaded.load();
    expect(reloaded.waitSeconds, 30);
    expect(await reloaded.unlock(Role.owner, '123456'), isFalse);
    now = now.add(const Duration(seconds: 30));
    expect(await reloaded.unlock(Role.owner, '123456'), isTrue);
    expect(reloaded.waitSeconds, 0);
  });
  test('corrupt storage fails closed', () async {
    store.value = '{}';
    await lock.load();
    expect(lock.failed, isTrue);
    expect(await lock.setup('123456', '654321'), isFalse);
  });
  testWidgets('setup shows both PIN confirmations', (tester) async {
    await lock.load();
    await tester.pumpWidget(MaterialApp(home: LockScreen(controller: lock)));
    expect(find.text('Confirm owner PIN'), findsOneWidget);
    expect(find.text('Confirm staff PIN'), findsOneWidget);
  });
}

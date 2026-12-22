import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:kitchenledger/data/ledger.dart';
import 'package:kitchenledger/data/money.dart';
import 'package:kitchenledger/data/reports.dart';

void main() {
  test(
    'starter combos are editable and sales retain the chosen price',
    () async {
      final db = Ledger(NativeDatabase.memory());
      addTearDown(db.close);
      await db.settings();
      final items = await db.rows('SELECT * FROM items');
      expect(items.length, 5);
      final combo = items.firstWhere((i) => i['name'] == 'Rice + Chicken');
      expect(combo['price'], 19000);
      expect(
        (await db.rows('SELECT * FROM components WHERE combo_id=?', [
          combo['id'] as int,
        ])).length,
        2,
      );
      final line = {...combo, 'qty': 2};
      await expectLater(db.sale([line], 'Cash', '', 'staff'), throwsStateError);
      await db.updateSettings({'preset_review': 'confirmed'});
      final id = await db.sale([line], 'Cash', '', 'staff');
      await db.updateItemPrice(combo['id'] as int, 20000);
      expect(
        (await db.rows('SELECT total FROM sales WHERE id=?', [
          id,
        ])).single['total'],
        38000,
      );
      expect(
        (await db.rows('SELECT price FROM lines WHERE sale_id=?', [
          id,
        ])).single['price'],
        19000,
      );
    },
  );
  test('integer money and India business boundaries', () {
    expect(parseRupees('123.45'), 12345);
    expect(parseRupees('0.1'), 10);
    expect(parseRupees('1.001'), isNull);
    expect(parseRupees('-2'), isNull);
    expect(rupees(123456789), '₹12,34,567.89');
    expect(
      businessDay(DateTime.parse('2026-01-02T19:00:00Z'), 240),
      '2026-01-02',
    );
    expect(
      businessDay(DateTime.parse('2026-01-02T22:30:00Z'), 240),
      '2026-01-03',
    );
    expect(
      dayBoundary('2026-01-03', 240).toIso8601String(),
      '2026-01-02T22:30:00.000Z',
    );
    expect(expectedCash(2000, 10000, 4000), 8000);
  });
  test('fixture week, combo price, close, void and restore', () async {
    final db = Ledger(NativeDatabase.memory());
    addTearDown(db.close);
    await db.settings();
    final item = <String, dynamic>{
      'name': 'Rice',
      'section': 'Ghee Rice',
      'price': 3000,
      'type': 'single',
      'pinned': true,
      'color': 0xff176b58,
      'sort': 0,
      'active': true,
    };
    await db.saveItem(item, [], 'owner');
    final rice =
        (await db.rows("SELECT id FROM items WHERE name='Rice'")).single['id']
            as int;
    await db.saveItem(
      {...item, 'name': 'Meal', 'type': 'combo', 'price': 5000},
      [
        {'id': rice, 'qty': 2},
      ],
      'owner',
    );
    final combo = (await db.rows(
      "SELECT id,price FROM items WHERE name='Meal'",
    )).single;
    expect(combo['price'], 5000); // Combo has its own price.
    final cats = await db.rows('SELECT * FROM categories');
    final raw = cats.firstWhere((c) => c['name'] == 'Raw material')['id'];
    final gas = cats.firstWhere((c) => c['name'] == 'Gas')['id'];
    for (var n = 1; n <= 7; n++) {
      final day = '2026-01-0$n';
      for (final payment in ['Cash', 'UPI']) {
        final amount = payment == 'Cash' ? 10000 : 5000;
        final id = await db.insert(
          'INSERT INTO sales(day,at,payment,note,total,role) VALUES (?,?,?,?,?,?)',
          [day, 1767225600000, payment, '', amount, 'staff'],
        );
        await db.exec(
          'INSERT INTO lines(sale_id,item_id,name,section,price,qty) VALUES (?,?,?,?,?,?)',
          [id, combo['id'], 'Meal', 'Ghee Rice', 5000, amount ~/ 5000],
        );
      }
      await db.expense({
        'day': day,
        'amount': 4000,
        'category': raw,
        'section': null,
        'payment': 'Cash',
        'note': '',
      }, 'owner');
      await db.expense({
        'day': day,
        'amount': 1000,
        'category': gas,
        'section': null,
        'payment': 'UPI',
        'note': '',
      }, 'owner');
    }
    final r = await makeReport(db, '2026-01-01', '2026-01-07');
    expect(r.sales, 105000);
    expect(r.expenses, 35000);
    expect(r.profit, 70000);
    expect(r.gross, 77000);
    expect(r.top.single['qty'], 21);
    await db.closeDay('2026-01-01', 2000, 8100, 'owner');
    expect(
      (await db.rows('SELECT difference FROM closes')).single['difference'],
      100,
    );
    await expectLater(
      db.expense({
        'day': '2026-01-01',
        'amount': 1,
        'category': raw,
        'section': null,
        'payment': 'Cash',
        'note': '',
      }, 'owner'),
      throwsStateError,
    );
    await db.reopen('2026-01-01', 'owner');
    final backup = await db.backup();
    final id =
        (await db.rows('SELECT id FROM sales LIMIT 1')).single['id'] as int;
    await db.voidEntry('sales', id, 'Correction', 'owner');
    expect(
      (await makeReport(db, '2026-01-01', '2026-01-07')).sales,
      lessThan(105000),
    );
    await db.restore(backup);
    expect((await makeReport(db, '2026-01-01', '2026-01-07')).sales, 105000);
  });
  test('version 1 migration preserves data and adds audit index', () async {
    final raw = sqlite3.openInMemory();
    final first = Ledger(
      NativeDatabase.opened(raw, closeUnderlyingOnClose: false),
    );
    await first.settings();
    await first.updateSettings({'business': 'Test kitchen'});
    await first.close();
    raw.execute('DROP INDEX audit_entity');
    raw.execute('PRAGMA user_version = 1');
    final migrated = Ledger(NativeDatabase.opened(raw));
    addTearDown(migrated.close);
    expect((await migrated.settings())['business'], 'Test kitchen');
    expect(
      (await migrated.rows(
        "SELECT name FROM sqlite_master WHERE name='audit_entity'",
      )).length,
      1,
    );
  });
  test('PDF and CSV exports handle special characters', () {
    expect(csvCell('=1+1'), '"\'=1+1"');
    expect(csvCell('a"b'), '"a""b"');
    final pdf = reportPdf(['Sales ₹10.00', '(test)']);
    expect(String.fromCharCodes(pdf.take(8)), '%PDF-1.4');
  });
}

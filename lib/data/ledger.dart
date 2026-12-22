import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';

import 'money.dart';

const sections = ['Ghee Rice', 'Chicken Piece', 'Sulaimani'];
const tables = [
  'settings',
  'categories',
  'items',
  'components',
  'sales',
  'lines',
  'expenses',
  'closes',
  'audit',
];

class Ledger extends GeneratedDatabase {
  Ledger(QueryExecutor executor) : super(executor);
  static Future<Ledger> open() async {
    final dir = await const MethodChannel('kitchenledger/storage')
        .invokeMethod<String>('directory');
    if (dir == null) throw StateError('Storage unavailable');
    final db = Ledger(
      NativeDatabase.createInBackground(File('$dir/kitchen.sqlite')),
    );
    await db.customSelect('SELECT 1').get();
    return db;
  }

  @override
  int get schemaVersion => 3;
  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => const [];
  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (_) async {
      await transaction(() async {
        for (final sql in _schema) {
          await customStatement(sql);
        }
        await customStatement(
          'CREATE INDEX audit_entity ON audit(entity,entity_id)',
        );
        for (final name in [
          'Raw material',
          'Gas',
          'Rent',
          'Electricity',
          'Salary',
          'Packaging',
          'Other',
        ]) {
          await exec('INSERT INTO categories(name,raw) VALUES (?,?)', [
            name,
            name == 'Raw material' ? 1 : 0,
          ]);
        }
        for (final entry in {
          'business': 'TrackSwift',
          'start': '240',
          'opening': '0',
        }.entries) {
          await exec('INSERT INTO settings(key,value) VALUES (?,?)', [
            entry.key,
            entry.value,
          ]);
        }
        await seedPresets();
      });
    },
    onUpgrade: (_, from, to) async {
      if (from < 1 || to > 3)
        throw StateError('Unsupported database upgrade $from to $to');
      await transaction(() async {
        if (from < 2)
          await customStatement(
            'CREATE INDEX IF NOT EXISTS audit_entity ON audit(entity,entity_id)',
          );
        if (from < 3) {
          await exec(
            "UPDATE settings SET value='TrackSwift' WHERE key='business' AND value='Kitchen Ledger'",
          );
          if ((await rows('SELECT id FROM items LIMIT 1')).isEmpty)
            await seedPresets();
        }
      });
    },
    beforeOpen: (_) async => customStatement('PRAGMA foreign_keys = ON'),
  );
  Future<void> exec(String sql, [List<Object?> args = const []]) =>
      customStatement(sql, args);

  Future<void> seedPresets() async {
    final ids = <int>[];
    for (final p in [
      ['Ghee Rice', 'Ghee Rice', 12000, 0xff176b58],
      ['Chicken Piece', 'Chicken Piece', 8000, 0xffa34b13],
      ['Sulaimani', 'Sulaimani', 2000, 0xff315da8],
    ]) {
      ids.add(
        await insert(
          'INSERT INTO items(name,section,price,type,pinned,color,sort,active) VALUES (?,?,?,\'single\',1,?,?,1)',
          [p[0], p[1], p[2], p[3], ids.length],
        ),
      );
    }
    for (final combo in [
      ['Rice + Chicken', 'Ghee Rice', 19000, 1],
      ['Rice + 2 Chicken', 'Ghee Rice', 27000, 2],
    ]) {
      final id = await insert(
        'INSERT INTO items(name,section,price,type,pinned,color,sort,active) VALUES (?,?,?,\'combo\',1,?,?,1)',
        [combo[0], combo[1], combo[2], 0xff8549a0, ids.length],
      );
      await exec(
        'INSERT INTO components(combo_id,item_id,qty) VALUES (?,?,?)',
        [id, ids[0], 1],
      );
      await exec(
        'INSERT INTO components(combo_id,item_id,qty) VALUES (?,?,?)',
        [id, ids[1], combo[3]],
      );
    }
    await exec(
      "INSERT OR REPLACE INTO settings(key,value) VALUES ('preset_review','pending')",
    );
  }

  Future<void> updateItemPrice(int id, int price) => transaction(() async {
    if (price <= 0 || price > 99999999999)
      throw StateError('Enter a valid price.');
    await exec('UPDATE items SET price=? WHERE id=?', [price, id]);
    await audit('owner', 'edit', 'item', id, 'Price changed');
  });

  Future<void> setItemActive(int id, bool active) => transaction(() async {
    await exec('UPDATE items SET active=? WHERE id=?', [active ? 1 : 0, id]);
    await audit(
      'owner',
      'edit',
      'item',
      id,
      active ? 'Activated' : 'Made inactive',
    );
  });
  Future<List<Map<String, dynamic>>> rows(
    String sql, [
    List<Object> args = const [],
  ]) async {
    final result = await customSelect(
      sql,
      variables: [
        for (final a in args)
          if (a is int) Variable<int>(a) else Variable<String>(a as String),
      ],
    ).get();
    return [for (final r in result) Map<String, dynamic>.from(r.data)];
  }

  Future<int> insert(String sql, List<Object?> args) => customInsert(
    sql,
    variables: [
      for (final a in args)
        if (a == null)
          const Variable<String>(null)
        else if (a is int)
          Variable<int>(a)
        else
          Variable<String>(a as String),
    ],
  );
  Future<Map<String, String>> settings() async => {
    for (final r in await rows('SELECT * FROM settings'))
      r['key'] as String: r['value'] as String,
  };
  Future<String> day([DateTime? time]) async => businessDay(
    time ?? DateTime.now(),
    int.parse((await settings())['start']!),
  );
  Future<void> audit(
    String role,
    String action,
    String entity,
    int id,
    String detail,
  ) => exec(
    'INSERT INTO audit(role,action,entity,entity_id,detail,at) VALUES (?,?,?,?,?,?)',
    [role, action, entity, id, detail, DateTime.now().millisecondsSinceEpoch],
  );
  Future<bool> locked(String day) async => (await rows(
    'SELECT day FROM closes WHERE day=? AND reopened=0',
    [day],
  )).isNotEmpty;
  Future<void> requireOpen(String day) async {
    if (await locked(day))
      throw StateError('This day is closed. Ask the owner to reopen it.');
  }

  Future<void> saveItem(
    Map<String, dynamic> item,
    List<Map<String, int>> parts,
    String role,
  ) => transaction(() async {
    final name = (item['name'] as String).trim();
    final price = item['price'] as int;
    final section = item['section'] as String;
    final combo = item['type'] == 'combo';
    if (name.isEmpty ||
        name.length > 80 ||
        price <= 0 ||
        !sections.contains(section) ||
        (combo && parts.isEmpty) ||
        parts.any((p) => p['qty']! < 1 || p['qty']! > 999)) {
      throw StateError('Check the item details and combo quantities.');
    }
    for (final part in parts) {
      if ((await rows(
        "SELECT id FROM items WHERE id=? AND type='single' AND active=1",
        [part['id']!],
      )).isEmpty) {
        throw StateError('Combos can contain active single items only.');
      }
    }
    final id = item['id'] as int?;
    final args = [
      name,
      section,
      price,
      combo ? 'combo' : 'single',
      item['pinned'] == true ? 1 : 0,
      item['color'] as int,
      item['sort'] as int,
      item['active'] == false ? 0 : 1,
    ];
    final saved =
        id ??
        await insert(
          'INSERT INTO items(name,section,price,type,pinned,color,sort,active) VALUES (?,?,?,?,?,?,?,?)',
          args,
        );
    if (id != null) {
      if (!combo &&
          (await rows('SELECT combo_id FROM components WHERE combo_id=?', [
            id,
          ])).isNotEmpty) {
        throw StateError(
          'Create a new single item instead of changing a combo type.',
        );
      }
      await exec(
        'UPDATE items SET name=?,section=?,price=?,type=?,pinned=?,color=?,sort=?,active=? WHERE id=?',
        [...args, id],
      );
      await exec('DELETE FROM components WHERE combo_id=?', [id]);
    }
    if (combo) {
      for (final p in parts) {
        await exec(
          'INSERT INTO components(combo_id,item_id,qty) VALUES (?,?,?)',
          [saved, p['id'], p['qty']],
        );
      }
    }
    await audit(role, id == null ? 'create' : 'edit', 'item', saved, name);
  });
  Future<int> sale(
    List<Map<String, dynamic>> cart,
    String payment,
    String note,
    String role,
  ) => transaction(() async {
    final now = DateTime.now();
    if ((await settings())['preset_review'] == 'pending') {
      throw StateError(
        'Ask the owner to review starter prices in Items first.',
      );
    }
    final d = await day(now);
    await requireOpen(d);
    if (cart.isEmpty ||
        !['Cash', 'UPI'].contains(payment) ||
        note.length > 300) {
      throw StateError('Check the sale details.');
    }
    var total = 0;
    for (final line in cart) {
      final qty = line['qty'] as int;
      final price = line['price'] as int;
      if (qty < 1 || qty > 999 || price <= 0 || price > 99999999999)
        throw StateError('Invalid amount.');
      total += qty * price;
    }
    final id = await insert(
      'INSERT INTO sales(day,at,payment,note,total,role) VALUES (?,?,?,?,?,?)',
      [d, now.millisecondsSinceEpoch, payment, note, total, role],
    );
    for (final l in cart) {
      await exec(
        'INSERT INTO lines(sale_id,item_id,name,section,price,qty) VALUES (?,?,?,?,?,?)',
        [id, l['id'], l['name'], l['section'], l['price'], l['qty']],
      );
    }
    await audit(role, 'create', 'sale', id, 'Sale');
    return id;
  });
  Future<void> expense(Map<String, dynamic> e, String role) => transaction(
    () async {
      final d = e['day'] as String;
      await requireOpen(d);
      final id = e['id'] as int?;
      if (id != null) {
        final old = (await rows(
          'SELECT * FROM expenses WHERE id=? AND voided_at IS NULL',
          [id],
        )).single;
        await requireOpen(old['day'] as String);
        if (role != 'owner' &&
            (old['role'] != role ||
                DateTime.now().millisecondsSinceEpoch - (old['at'] as int) >
                    600000)) {
          throw StateError('Only recent entries made by staff can be edited.');
        }
      }
      if ((e['amount'] as int) <= 0 ||
          !['Cash', 'UPI'].contains(e['payment']) ||
          (e['note'] as String).length > 300 ||
          (e['section'] != null && !sections.contains(e['section']))) {
        throw StateError('Check the expense details.');
      }
      final args = [
        d,
        e['amount'],
        e['category'],
        e['section'],
        e['payment'],
        e['note'],
      ];
      final saved =
          id ??
          await insert(
            'INSERT INTO expenses(day,amount,category,section,payment,note,at,role) VALUES (?,?,?,?,?,?,?,?)',
            [...args, DateTime.now().millisecondsSinceEpoch, role],
          );
      if (id != null)
        await exec(
          'UPDATE expenses SET day=?,amount=?,category=?,section=?,payment=?,note=? WHERE id=?',
          [...args, id],
        );
      await audit(
        role,
        id == null ? 'create' : 'edit',
        'expense',
        saved,
        'Expense',
      );
    },
  );
  Future<void> voidEntry(String table, int id, String reason, String role) =>
      transaction(() async {
        if (!['sales', 'expenses'].contains(table) ||
            reason.trim().isEmpty ||
            reason.length > 300)
          throw StateError('Enter a reason.');
        final r = (await rows(
          'SELECT * FROM $table WHERE id=? AND voided_at IS NULL',
          [id],
        )).single;
        await requireOpen(r['day'] as String);
        final age = DateTime.now().millisecondsSinceEpoch - (r['at'] as int);
        if (role != 'owner' && (r['role'] != role || age < 0 || age > 600000)) {
          throw StateError(
            'Staff can void only their own entries within 10 minutes.',
          );
        }
        await exec('UPDATE $table SET voided_at=?,void_reason=? WHERE id=?', [
          DateTime.now().millisecondsSinceEpoch,
          reason.trim(),
          id,
        ]);
        await audit(role, 'void', table, id, reason.trim());
      });
  Future<void> closeDay(String d, int opening, int counted, String role) =>
      transaction(() async {
        if (role != 'owner' || opening < 0 || counted < 0)
          throw StateError('Owner access required.');
        await requireOpen(d);
        final totals = await rows(
          "SELECT COALESCE(SUM(total),0) AS n FROM sales WHERE day=? AND payment='Cash' AND voided_at IS NULL",
          [d],
        );
        final expenses = await rows(
          "SELECT COALESCE(SUM(amount),0) AS n FROM expenses WHERE day=? AND payment='Cash' AND voided_at IS NULL",
          [d],
        );
        final expected = expectedCash(
          opening,
          totals.single['n'] as int,
          expenses.single['n'] as int,
        );
        await exec(
          'INSERT OR REPLACE INTO closes(day,opening,counted,expected,difference,reopened,at) VALUES (?,?,?,?,?,0,?)',
          [
            d,
            opening,
            counted,
            expected,
            counted - expected,
            DateTime.now().millisecondsSinceEpoch,
          ],
        );
        await audit(role, 'close', 'day', 0, d);
      });
  Future<void> reopen(String d, String role) => transaction(() async {
    if (role != 'owner') throw StateError('Owner access required.');
    await exec('UPDATE closes SET reopened=1 WHERE day=?', [d]);
    await audit(role, 'reopen', 'day', 0, d);
  });
  Future<void> updateSettings(Map<String, String> values) =>
      transaction(() async {
        for (final e in values.entries) {
          await exec(
            'INSERT OR REPLACE INTO settings(key,value) VALUES (?,?)',
            [e.key, e.value],
          );
        }
        await audit('owner', 'edit', 'settings', 0, 'Settings');
      });
  Future<Map<String, dynamic>> backup() => transaction(
    () async => {
      'version': 1,
      'created': DateTime.now().toUtc().toIso8601String(),
      'tables': {for (final t in tables) t: await rows('SELECT * FROM $t')},
    },
  );
  Future<void> restore(Map<String, dynamic> data) => transaction(() async {
    if (data['version'] != 1 || data['tables'] is! Map)
      throw const FormatException('Unsupported backup');
    final source = data['tables'] as Map;
    for (final t in tables) {
      if (source[t] is! List) throw const FormatException('Missing table');
    }
    final validated = <String, List<Map<String, dynamic>>>{};
    for (final t in tables) {
      final info = await rows('PRAGMA table_info($t)');
      final columns = [for (final c in info) c['name'] as String];
      validated[t] = [];
      for (final raw in source[t] as List) {
        if (raw is! Map ||
            raw.keys.any((k) => !columns.contains(k)) ||
            raw.values.any((v) => v != null && v is! int && v is! String))
          throw const FormatException('Invalid row');
        if (raw.isEmpty) throw const FormatException('Empty row');
        validated[t]!.add(Map<String, dynamic>.from(raw));
      }
    }
    // Preserve existing history. Restored records receive new IDs.
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final table in ['sales', 'expenses']) {
      for (final r in await rows(
        'SELECT id FROM $table WHERE voided_at IS NULL',
      )) {
        await exec('UPDATE $table SET voided_at=?,void_reason=? WHERE id=?', [
          now,
          'Replaced by backup restore',
          r['id'],
        ]);
        await audit(
          'owner',
          'void',
          table,
          r['id'] as int,
          'Replaced by backup restore',
        );
      }
    }
    await exec('UPDATE items SET active=0');
    await exec('UPDATE closes SET reopened=1');
    final ids = <String, Map<int, int>>{
      for (final t in ['categories', 'items', 'sales', 'expenses']) t: {},
    };
    Future<int> add(String table, Map<String, dynamic> row) {
      final keys = row.keys.toList();
      return insert(
        'INSERT INTO $table(${keys.join(',')}) VALUES (${List.filled(keys.length, '?').join(',')})',
        [for (final k in keys) row[k] as Object?],
      );
    }

    int mapped(String table, Object? id) =>
        ids[table]![id] ?? (throw const FormatException('Missing reference'));
    for (final r in validated['settings']!) {
      await exec('INSERT OR REPLACE INTO settings(key,value) VALUES (?,?)', [
        r['key'],
        r['value'],
      ]);
    }
    for (final r in validated['categories']!) {
      final existing = await rows('SELECT id FROM categories WHERE name=?', [
        r['name'] as String,
      ]);
      final id = existing.isEmpty
          ? await add('categories', Map.of(r)..remove('id'))
          : existing.single['id'] as int;
      ids['categories']![r['id'] as int] = id;
    }
    for (final r in validated['items']!) {
      ids['items']![r['id'] as int] = await add(
        'items',
        Map.of(r)..remove('id'),
      );
    }
    for (final r in validated['components']!) {
      await add('components', {
        ...r,
        'combo_id': mapped('items', r['combo_id']),
        'item_id': mapped('items', r['item_id']),
      });
    }
    for (final r in validated['sales']!) {
      ids['sales']![r['id'] as int] = await add(
        'sales',
        Map.of(r)..remove('id'),
      );
    }
    for (final r in validated['lines']!) {
      await add('lines', {
        ...(Map.of(r)..remove('id')),
        'sale_id': mapped('sales', r['sale_id']),
        'item_id': r['item_id'] == null ? null : mapped('items', r['item_id']),
      });
    }
    for (final r in validated['expenses']!) {
      ids['expenses']![r['id'] as int] = await add('expenses', {
        ...(Map.of(r)..remove('id')),
        'category': mapped('categories', r['category']),
      });
    }
    for (final r in validated['closes']!) {
      await exec(
        'INSERT OR REPLACE INTO closes(day,opening,counted,expected,difference,reopened,at) VALUES (?,?,?,?,?,?,?)',
        [
          r['day'],
          r['opening'],
          r['counted'],
          r['expected'],
          r['difference'],
          r['reopened'],
          r['at'],
        ],
      );
    }
    for (final r in validated['audit']!) {
      await add('audit', {
        'role': r['role'],
        'action': r['action'],
        'entity': 'restored:${r['entity']}',
        'entity_id': r['entity_id'],
        'detail': r['detail'],
        'at': r['at'],
      });
    }
    if ((await rows('PRAGMA foreign_key_check')).isNotEmpty)
      throw const FormatException('Invalid references');
    final s = await settings();
    final start = int.tryParse(s['start'] ?? '');
    final opening = int.tryParse(s['opening'] ?? '');
    if (start == null ||
        start < 0 ||
        start >= 1440 ||
        opening == null ||
        opening < 0 ||
        (s['business'] ?? '').trim().isEmpty ||
        (await rows(
          "SELECT id FROM sales WHERE payment NOT IN ('Cash','UPI') OR role NOT IN ('owner','staff') LIMIT 1",
        )).isNotEmpty ||
        (await rows("SELECT id FROM lines WHERE price<=0 OR qty<=0 LIMIT 1"))
            .isNotEmpty ||
        (await rows(
          "SELECT id FROM expenses WHERE payment NOT IN ('Cash','UPI') OR role NOT IN ('owner','staff') LIMIT 1",
        )).isNotEmpty) {
      throw const FormatException('Invalid ledger data');
    }
    await audit('owner', 'restore', 'backup', 0, 'Backup restored');
  });
}

const _schema = [
  'CREATE TABLE settings(key TEXT PRIMARY KEY,value TEXT NOT NULL)',
  'CREATE TABLE categories(id INTEGER PRIMARY KEY,name TEXT NOT NULL UNIQUE,raw INTEGER NOT NULL DEFAULT 0)',
  'CREATE TABLE items(id INTEGER PRIMARY KEY,name TEXT NOT NULL,section TEXT NOT NULL,price INTEGER NOT NULL CHECK(price>0),type TEXT NOT NULL CHECK(type IN (\'single\',\'combo\')),pinned INTEGER NOT NULL,color INTEGER NOT NULL,sort INTEGER NOT NULL,active INTEGER NOT NULL)',
  'CREATE TABLE components(combo_id INTEGER NOT NULL REFERENCES items(id),item_id INTEGER NOT NULL REFERENCES items(id),qty INTEGER NOT NULL CHECK(qty>0),PRIMARY KEY(combo_id,item_id))',
  'CREATE TABLE sales(id INTEGER PRIMARY KEY,day TEXT NOT NULL,at INTEGER NOT NULL,payment TEXT NOT NULL,note TEXT NOT NULL,total INTEGER NOT NULL CHECK(total>0),role TEXT NOT NULL,voided_at INTEGER,void_reason TEXT)',
  'CREATE TABLE lines(id INTEGER PRIMARY KEY,sale_id INTEGER NOT NULL REFERENCES sales(id),item_id INTEGER REFERENCES items(id),name TEXT NOT NULL,section TEXT NOT NULL,price INTEGER NOT NULL,qty INTEGER NOT NULL)',
  'CREATE TABLE expenses(id INTEGER PRIMARY KEY,day TEXT NOT NULL,amount INTEGER NOT NULL CHECK(amount>0),category INTEGER NOT NULL REFERENCES categories(id),section TEXT,payment TEXT NOT NULL,note TEXT NOT NULL,at INTEGER NOT NULL,role TEXT NOT NULL,voided_at INTEGER,void_reason TEXT)',
  'CREATE TABLE closes(day TEXT PRIMARY KEY,opening INTEGER NOT NULL,counted INTEGER NOT NULL,expected INTEGER NOT NULL,difference INTEGER NOT NULL,reopened INTEGER NOT NULL,at INTEGER NOT NULL)',
  'CREATE TABLE audit(id INTEGER PRIMARY KEY,role TEXT NOT NULL,action TEXT NOT NULL,entity TEXT NOT NULL,entity_id INTEGER NOT NULL,detail TEXT NOT NULL,at INTEGER NOT NULL)',
  'CREATE INDEX sales_day ON sales(day)',
  'CREATE INDEX expenses_day ON expenses(day)',
];

import 'dart:async';
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../data/ledger.dart';
import '../data/money.dart';
import '../data/reports.dart';
import '../data/transfer.dart';
import '../security/lock_controller.dart';
import 'forms.dart';
import 'brand_mark.dart';
import 'track_reports.dart';
import 'track_surfaces.dart';

const titles = {
  '/sell': 'Sell',
  '/today': 'Today',
  '/expenses': 'Expenses',
  '/reports': 'Reports',
  '/items': 'Items',
  '/settings': 'Settings',
};
const colors = [
  0xff176b58,
  0xffa34b13,
  0xff315da8,
  0xff8549a0,
  0xff9c3548,
  0xff526373,
];
const colorNames = ['Green', 'Orange', 'Blue', 'Purple', 'Red', 'Slate'];

class LedgerPage extends StatefulWidget {
  const LedgerPage({
    super.key,
    required this.path,
    required this.lock,
    required this.db,
  });
  final String path;
  final LockController lock;
  final Ledger db;
  @override
  State<LedgerPage> createState() => _LedgerPageState();
}

class _LedgerPageState extends State<LedgerPage> {
  Ledger get db => widget.db;
  String get role => widget.lock.role?.name ?? 'staff';
  bool get owner => widget.lock.role == Role.owner;
  late Future<Map<String, dynamic>> data;
  final cart = <int, int>{};
  String payment = 'Cash';
  String note = '';
  int? lastSale;
  DateTime? lastAt;
  Timer? undoTimer;
  bool working = false;
  String period = 'Day';
  String? from, to, closeDate;
  @override
  void initState() {
    super.initState();
    data = load();
  }

  @override
  void didUpdateWidget(covariant LedgerPage old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) data = load();
  }

  @override
  void dispose() {
    undoTimer?.cancel();
    super.dispose();
  }

  Future<Map<String, dynamic>> load() async {
    final settings = await db.settings();
    final today = businessDay(DateTime.now(), int.parse(settings['start']!));
    final result = <String, dynamic>{'settings': settings, 'today': today};
    switch (widget.path) {
      case '/sell':
      case '/items':
        result['items'] = await db.rows(
          'SELECT * FROM items ORDER BY pinned DESC,sort,name',
        );
        result['parts'] = await db.rows('SELECT * FROM components');
      case '/today':
        result['sales'] = await db.rows(
          'SELECT * FROM sales WHERE day=? ORDER BY at DESC',
          [today],
        );
        result['expenses'] = await db.rows(
          'SELECT e.*,c.name category_name FROM expenses e JOIN categories c ON c.id=e.category WHERE day=? ORDER BY at DESC',
          [today],
        );
        result['report'] = await makeReport(db, today, today);
      case '/expenses':
        result['categories'] = await db.rows(
          'SELECT * FROM categories ORDER BY id',
        );
        result['expenses'] = await db.rows(
          'SELECT e.*,c.name category_name FROM expenses e JOIN categories c ON c.id=e.category ORDER BY at DESC',
        );
      case '/reports':
        if (period != 'Custom' || from == null || to == null) {
          final p = switch (period) {
            'Month' => ReportPeriod.month,
            'Quarter' => ReportPeriod.quarter,
            'Year' => ReportPeriod.year,
            _ => ReportPeriod.day,
          };
          final range = computePeriodRange(p, today);
          from = range.from;
          to = range.to;
        }
        result['report'] = await makeReport(db, from!, to!);
      case '/close':
        final d = closeDate ?? today;
        result['report'] = await makeReport(db, d, d);
        result['close'] = await db.rows('SELECT * FROM closes WHERE day=?', [
          d,
        ]);
        result['cash'] = await db.rows(
          "SELECT COALESCE(SUM(total),0) n FROM sales WHERE day=? AND payment='Cash' AND voided_at IS NULL",
          [d],
        );
        result['cashExp'] = await db.rows(
          "SELECT COALESCE(SUM(amount),0) n FROM expenses WHERE day=? AND payment='Cash' AND voided_at IS NULL",
          [d],
        );
    }
    return result;
  }

  void refresh() {
    if (mounted) setState(() => data = load());
  }

  Future<void> run(Future<void> Function() action) async {
    if (working) return;
    setState(() => working = true);
    try {
      await action();
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e is StateError
                  ? e.message
                  : e is FormatException
                  ? 'The file or date is invalid.'
                  : 'Could not finish. Please try again.',
            ),
          ),
        );
    } finally {
      if (mounted) {
        setState(() => working = false);
        refresh();
      }
    }
  }

  Future<T> external<T>(Future<T> Function() action) async {
    widget.lock.externalActivity = true;
    try {
      return await action();
    } finally {
      widget.lock.externalActivity = false;
    }
  }

  Future<Map<String, String>?> fields(String title, List<FieldSpec> specs) =>
      showFields(context, title, specs);
  Future<void> editItem(
    Map<String, dynamic>? item,
    List<Map<String, dynamic>> items,
    List<Map<String, dynamic>> parts,
  ) async {
    final singles = items
        .where(
          (i) =>
              i['type'] == 'single' &&
              i['active'] == 1 &&
              i['id'] != item?['id'],
        )
        .toList();
    final existing = {
      for (final p in parts.where((p) => p['combo_id'] == item?['id']))
        p['item_id']: p['qty'],
    };
    final selected = await fields(item == null ? 'Add item' : 'Edit item', [
      FieldSpec('name', 'Name', value: item?['name'] as String? ?? ''),
      FieldSpec(
        'section',
        'Section',
        options: sections,
        value: item?['section'] as String? ?? '',
      ),
      FieldSpec(
        'price',
        'Price in rupees',
        number: true,
        value: item == null ? '' : decimal(item['price'] as int),
      ),
      if (item == null)
        const FieldSpec('type', 'Type', options: ['single', 'combo']),
      FieldSpec(
        'pin',
        'Quick button',
        options: const ['Yes', 'No'],
        value: item?['pinned'] == 0 ? 'No' : 'Yes',
      ),
      FieldSpec(
        'active',
        'Active',
        options: const ['Yes', 'No'],
        value: item?['active'] == 0 ? 'No' : 'Yes',
      ),
      FieldSpec(
        'color',
        'Button colour',
        options: colorNames,
        value: item == null
            ? ''
            : colorNames[colors
                  .indexOf(item['color'] as int)
                  .clamp(0, colors.length - 1)],
      ),
      FieldSpec(
        'sort',
        'Sort order',
        number: true,
        value: '${item?['sort'] ?? 0}',
      ),
    ]);
    if (selected == null || !mounted) return;
    final price = parseRupees(selected['price']!);
    final sort = int.tryParse(selected['sort']!);
    if (price == null || price <= 0 || sort == null || sort < 0 || sort > 9999)
      throw StateError('Enter a valid price and sort order.');
    final type = item?['type'] as String? ?? selected['type']!;
    final components = <Map<String, int>>[];
    if (type == 'combo') {
      if (singles.isEmpty) throw StateError('Add a single item first.');
      final quantities = await fields('Combo quantities', [
        for (final i in singles)
          FieldSpec(
            '${i['id']}',
            i['name'] as String,
            number: true,
            value: '${existing[i['id']] ?? 0}',
          ),
      ]);
      if (quantities == null) return;
      for (final i in singles) {
        final q = int.tryParse(quantities['${i['id']}']!);
        if (q == null || q < 0 || q > 999)
          throw StateError('Use whole quantities from 0 to 999.');
        if (q > 0) components.add({'id': i['id'] as int, 'qty': q});
      }
    }
    await db.saveItem(
      {
        'id': item?['id'],
        'name': selected['name'],
        'section': selected['section'],
        'price': price,
        'type': type,
        'pinned': selected['pin'] == 'Yes',
        'active': selected['active'] == 'Yes',
        'color': colors[colorNames.indexOf(selected['color']!)],
        'sort': sort,
      },
      components,
      role,
    );
  }

  String decimal(int p) =>
      '${p ~/ 100}.${(p % 100).toString().padLeft(2, '0')}';
  Future<void> otherAmount() async {
    final f = await fields('Other amount', [
      const FieldSpec('amount', 'Amount in rupees', number: true),
      const FieldSpec('section', 'Section', options: sections),
      const FieldSpec('name', 'Description', value: 'Other sale'),
    ]);
    if (f == null) return;
    final p = parseRupees(f['amount']!);
    if (p == null || p <= 0) throw StateError('Enter a valid amount.');
    setState(() => cart[-DateTime.now().microsecondsSinceEpoch] = 1);
    other[cart.keys.last] = {
      'id': null,
      'name': f['name'],
      'section': f['section'],
      'price': p,
    };
  }

  final other = <int, Map<String, dynamic>>{};
  Future<void> saveSale(List<Map<String, dynamic>> lines) async {
    final id = await db.sale(lines, payment, note, role);
    cart.clear();
    other.clear();
    note = '';
    lastSale = id;
    lastAt = DateTime.now();
    undoTimer?.cancel();
    undoTimer = Timer(const Duration(seconds: 10), () {
      if (mounted) setState(() => lastSale = null);
    });
  }

  Future<void> editExpense(
    Map<String, dynamic>? e,
    List<Map<String, dynamic>> cats,
    String today,
  ) async {
    final names = [for (final c in cats) c['name'] as String];
    final f = await fields(e == null ? 'Add expense' : 'Edit expense', [
      FieldSpec(
        'amount',
        'Amount in rupees',
        number: true,
        value: e == null ? '' : decimal(e['amount'] as int),
      ),
      FieldSpec(
        'category',
        'Category',
        options: names,
        value: e?['category_name'] as String? ?? '',
      ),
      FieldSpec(
        'section',
        'Section',
        options: const ['Shared', ...sections],
        value: e?['section'] as String? ?? '',
      ),
      FieldSpec(
        'payment',
        'Payment',
        options: const ['Cash', 'UPI'],
        value: e?['payment'] as String? ?? '',
      ),
      FieldSpec(
        'day',
        'Business date',
        date: true,
        value: e?['day'] as String? ?? today,
      ),
      FieldSpec(
        'note',
        'Note',
        optional: true,
        value: e?['note'] as String? ?? '',
      ),
    ]);
    if (f == null) return;
    final amount = parseRupees(f['amount']!);
    if (amount == null || amount <= 0)
      throw StateError('Enter a valid amount.');
    await db.expense({
      'id': e?['id'],
      'amount': amount,
      'category': cats[names.indexOf(f['category']!)]['id'],
      'section': f['section'] == 'Shared' ? null : f['section'],
      'payment': f['payment'],
      'day': f['day'],
      'note': f['note'],
    }, role);
  }

  Future<void> voidEntry(String table, int id) async {
    final f = await fields('Void entry', [const FieldSpec('reason', 'Reason')]);
    if (f != null) await db.voidEntry(table, id, f['reason']!, role);
  }

  Future<void> closeDay(Map<String, dynamic> d) async {
    final day = closeDate ?? d['today'] as String;
    final defaultCash = int.parse((d['settings'] as Map)['opening'] as String);
    final f = await fields('Close $day', [
      FieldSpec(
        'opening',
        'Opening cash in rupees',
        number: true,
        value: decimal(defaultCash),
      ),
      const FieldSpec('counted', 'Counted cash in rupees', number: true),
    ]);
    if (f == null) return;
    final opening = parseRupees(f['opening']!),
        counted = parseRupees(f['counted']!);
    if (opening == null || counted == null)
      throw StateError('Enter valid cash amounts.');
    await db.closeDay(day, opening, counted, role);
  }

  Future<void> settings(Map<String, String> s) async {
    final f = await fields('Business settings', [
      FieldSpec('business', 'Business name', value: s['business']!),
      FieldSpec(
        'start',
        'Day starts at (HH:mm)',
        value:
            '${(int.parse(s['start']!) ~/ 60).toString().padLeft(2, '0')}:${(int.parse(s['start']!) % 60).toString().padLeft(2, '0')}',
      ),
      FieldSpec(
        'opening',
        'Default opening cash in rupees',
        number: true,
        value: decimal(int.parse(s['opening']!)),
      ),
    ]);
    if (f == null) return;
    final match = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$')
        .firstMatch(f['start']!);
    final opening = parseRupees(f['opening']!);
    if (match == null || opening == null || f['business']!.length > 80)
      throw StateError('Check the business name, time and cash amount.');
    if (f['start'] !=
            '${(int.parse(s['start']!) ~/ 60).toString().padLeft(2, '0')}:${(int.parse(s['start']!) % 60).toString().padLeft(2, '0')}' &&
        (await db.rows('SELECT id FROM sales LIMIT 1')).isNotEmpty) {
      if (!mounted ||
          !await confirmAction(
            context,
            'Change day start',
            'Existing entries keep their original business dates. Continue?',
          ))
        return;
    }
    await db.updateSettings({
      'business': f['business']!,
      'start': '${int.parse(match[1]!) * 60 + int.parse(match[2]!)}',
      'opening': '$opening',
    });
  }

  Future<void> changePin() async {
    final f = await fields('Change PIN', [
      const FieldSpec('role', 'PIN to change', options: ['owner', 'staff']),
      const FieldSpec('current', 'Current owner PIN', secret: true),
      const FieldSpec('new', 'New PIN', secret: true),
      const FieldSpec('confirm', 'Confirm new PIN', secret: true),
    ]);
    if (f == null) return;
    if (f['new'] != f['confirm'] ||
        !await widget.lock.changePin(
          Role.values.byName(f['role']!),
          f['current']!,
          f['new']!,
        )) {
      throw StateError(
        'Check the owner PIN and choose a different new PIN with 6 to 12 digits.',
      );
    }
  }

  List<Map<String, dynamic>> list(Map<String, dynamic> d, String key) =>
      (d[key] as List? ?? []).cast<Map<String, dynamic>>();
  Widget button(String label, VoidCallback? action, {IconData? icon}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: OutlinedButton.icon(
          onPressed: working ? null : action,
          icon: Icon(icon ?? Icons.chevron_right),
          label: Text(label),
        ),
      );
  Widget heading(String s) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 8),
    child: Text(s, style: Theme.of(context).textTheme.titleLarge),
  );
  Widget metric(String label, int value) => ListTile(
    dense: false,
    title: Text(label),
    trailing: Text(
      rupees(value),
      style: const TextStyle(
        fontWeight: FontWeight.bold,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    ),
  );
  void go(String path) => context.go(path);
  void menu() {
    final items = <TrackMenuItem>[
      const TrackMenuItem(
        id: '/sell',
        label: 'Sell',
        icon: Icons.point_of_sale_outlined,
        selectedIcon: Icons.point_of_sale,
        group: 'Workspace',
      ),
      const TrackMenuItem(
        id: '/today',
        label: 'Today',
        icon: Icons.today_outlined,
        selectedIcon: Icons.today,
        group: 'Workspace',
      ),
      const TrackMenuItem(
        id: '/expenses',
        label: 'Expenses',
        icon: Icons.receipt_long_outlined,
        selectedIcon: Icons.receipt_long,
        group: 'Workspace',
      ),
      if (owner) ...const [
        TrackMenuItem(
          id: '/items',
          label: 'Items',
          icon: Icons.inventory_2_outlined,
          selectedIcon: Icons.inventory_2,
          group: 'Operations',
        ),
        TrackMenuItem(
          id: '/reports',
          label: 'Reports',
          icon: Icons.bar_chart_outlined,
          selectedIcon: Icons.bar_chart,
          group: 'Operations',
        ),
        TrackMenuItem(
          id: '/close',
          label: 'Close day',
          icon: Icons.fact_check_outlined,
          selectedIcon: Icons.fact_check,
          group: 'Operations',
        ),
        TrackMenuItem(
          id: '/settings',
          label: 'Settings',
          icon: Icons.tune_outlined,
          selectedIcon: Icons.tune,
          group: 'Operations',
        ),
      ],
    ];
    showTrackMenuSheet(
      context: context,
      items: items,
      selectedId: widget.path,
      badge: owner ? 'Owner' : 'Staff',
      onSelect: go,
    );
  }

  List<Map<String, dynamic>> cartLines(List<Map<String, dynamic>> items) => [
    for (final e in cart.entries)
      if (e.value > 0)
        {
          ...(other[e.key] ?? items.firstWhere((i) => i['id'] == e.key)),
          'qty': e.value,
        },
  ];
  Widget sell(Map<String, dynamic> d) {
    final pending = (d['settings'] as Map)['preset_review'] == 'pending';
    final items = list(d, 'items').where((i) => i['active'] == 1).toList();
    final lines = cartLines(items);
    final total = lines.fold<int>(
      0,
      (n, l) => n + (l['price'] as int) * (l['qty'] as int),
    );
    Widget itemButton(Map<String, dynamic> i) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Color(i['color'] as int),
                foregroundColor: Colors.white,
                minimumSize: const Size(48, 64),
                alignment: Alignment.centerLeft,
              ),
              onPressed: () => setState(() {
                final id = i['id'] as int;
                if ((cart[id] ?? 0) < 999) cart[id] = (cart[id] ?? 0) + 1;
              }),
              child: Text('${i['name']}  ·  ${rupees(i['price'] as int)}'),
            ),
          ),
          if ((cart[i['id']] ?? 0) > 0) ...[
            IconButton(
              onPressed: () =>
                  setState(() => cart[i['id'] as int] = cart[i['id']]! - 1),
              icon: const Icon(Icons.remove_circle_outline),
            ),
            Text('${cart[i['id']]}'),
          ],
        ],
      ),
    );
    Widget quickTile(Map<String, dynamic> i) {
      final id = i['id'] as int;
      final count = cart[id] ?? 0;
      return Material(
        color: Color(i['color'] as int),
        borderRadius: BorderRadius.circular(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => setState(() {
                if (count < 999) cart[id] = count + 1;
              }),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      i['name'] as String,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      rupees(i['price'] as int),
                      style: const TextStyle(color: Colors.white),
                    ),
                  ],
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  tooltip: 'Remove one',
                  onPressed: count == 0
                      ? null
                      : () => setState(() => cart[id] = count - 1),
                  icon: const Icon(Icons.remove, color: Colors.white),
                ),
                Text(
                  '$count',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                IconButton(
                  tooltip: 'Add one',
                  onPressed: () => setState(() {
                    if (count < 999) cart[id] = count + 1;
                  }),
                  icon: const Icon(Icons.add, color: Colors.white),
                ),
              ],
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              if (items.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    owner
                        ? 'Add your first item in Items to start selling.'
                        : 'Ask the owner to add items.',
                  ),
                ),
              if (pending)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.info_outline),
                    title: const Text('Starter prices need review'),
                    subtitle: const Text(
                      'Edit prices in Items before your first sale.',
                    ),
                    trailing: owner
                        ? TextButton(
                            onPressed: () => go('/items'),
                            child: const Text('Review'),
                          )
                        : null,
                  ),
                ),
              if (items.any((i) => i['pinned'] == 1)) heading('Quick sell'),
              LayoutBuilder(
                builder: (context, constraints) {
                  final two =
                      constraints.maxWidth >= 320 &&
                      MediaQuery.textScalerOf(context).scale(16) <= 22;
                  final width = two
                      ? (constraints.maxWidth - 12) / 2
                      : constraints.maxWidth;
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final i in items.where((i) => i['pinned'] == 1))
                        SizedBox(width: width, child: quickTile(i)),
                    ],
                  );
                },
              ),
              for (final section in sections) ...[
                if (items.any(
                  (i) => i['section'] == section && i['pinned'] == 0,
                ))
                  heading(section),
                for (final i in items.where(
                  (i) => i['section'] == section && i['pinned'] == 0,
                ))
                  itemButton(i),
              ],
              button(
                'Other amount',
                () => run(otherAmount),
                icon: Icons.dialpad,
              ),
              if (lines.isNotEmpty) heading('Current sale'),
              for (final l in lines)
                ListTile(
                  title: Text('${l['name']} × ${l['qty']}'),
                  subtitle: Text(
                    rupees((l['price'] as int) * (l['qty'] as int)),
                  ),
                  trailing: IconButton(
                    tooltip: 'Remove one',
                    onPressed: () => setState(() {
                      final id = cart.entries
                          .firstWhere(
                            (e) =>
                                e.value > 0 &&
                                (other[e.key]?['name'] == l['name'] ||
                                    e.key == l['id']),
                          )
                          .key;
                      cart[id] = cart[id]! - 1;
                    }),
                    icon: const Icon(Icons.remove),
                  ),
                ),
              if (lines.isNotEmpty)
                TextButton(
                  onPressed: () => run(() async {
                    final f = await fields('Sale note', [
                      FieldSpec('note', 'Note', optional: true, value: note),
                    ]);
                    if (f != null) note = f['note']!;
                  }),
                  child: Text(note.isEmpty ? 'Add note' : 'Edit note'),
                ),
            ],
          ),
        ),
        Material(
          elevation: 8,
          color: Theme.of(context).colorScheme.surfaceContainer,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (lastSale != null &&
                      lastAt != null &&
                      DateTime.now().difference(lastAt!).inSeconds < 10)
                    TextButton.icon(
                      onPressed: working
                          ? null
                          : () => run(() async {
                              await db.voidEntry(
                                'sales',
                                lastSale!,
                                'Undo sale',
                                role,
                              );
                              lastSale = null;
                            }),
                      icon: const Icon(Icons.undo),
                      label: const Text('Undo last sale'),
                    ),
                  Text(
                    rupees(total),
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'Cash', label: Text('Cash')),
                      ButtonSegment(value: 'UPI', label: Text('UPI')),
                    ],
                    selected: {payment},
                    onSelectionChanged: (v) =>
                        setState(() => payment = v.first),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: working || lines.isEmpty
                          ? null
                          : () => run(() => saveSale(lines)),
                      child: const Text('Save sale'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget itemsPage(Map<String, dynamic> d) {
    final items = list(d, 'items'), parts = list(d, 'parts');
    final pending = (d['settings'] as Map)['preset_review'] == 'pending';
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (pending)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Starter items and prices',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'These prices are examples. Edit each item or combo to match your menu, then confirm.',
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => run(() async {
                      if (await confirmAction(
                        context,
                        'Confirm prices',
                        'Are all item and combo prices correct?',
                      )) {
                        await db.updateSettings({'preset_review': 'confirmed'});
                      }
                    }),
                    child: const Text('Confirm menu prices'),
                  ),
                ],
              ),
            ),
          ),
        button(
          'Add item',
          () => run(() => editItem(null, items, parts)),
          icon: Icons.add,
        ),
        for (final section in sections) ...[
          heading(section),
          for (final i in items.where((i) => i['section'] == section))
            Card(
              child: ListTile(
                title: Text(i['name'] as String),
                subtitle: Text(
                  '${rupees(i['price'] as int)} · ${i['type']} · ${i['active'] == 1 ? 'Active' : 'Inactive'}',
                ),
                trailing: PopupMenuButton<String>(
                  tooltip: 'Item actions',
                  onSelected: (action) => run(() async {
                    if (action == 'price') {
                      final f = await fields('Change price', [
                        FieldSpec(
                          'price',
                          'Price in rupees',
                          number: true,
                          value: decimal(i['price'] as int),
                        ),
                      ]);
                      if (f == null) return;
                      final price = parseRupees(f['price']!);
                      if (price == null)
                        throw StateError('Enter a valid price.');
                      await db.updateItemPrice(i['id'] as int, price);
                    } else if (action == 'edit') {
                      await editItem(i, items, parts);
                    } else {
                      await db.setItemActive(i['id'] as int, i['active'] != 1);
                    }
                  }),
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'price',
                      child: Text('Change price'),
                    ),
                    const PopupMenuItem(
                      value: 'edit',
                      child: Text('Edit details'),
                    ),
                    PopupMenuItem(
                      value: 'active',
                      child: Text(
                        i['active'] == 1 ? 'Make inactive' : 'Activate',
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget todayPage(Map<String, dynamic> d) {
    final report = d['report'] as Report;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        heading('Business date · ${d['today']}'),
        metric('Sales', report.sales),
        metric('Expenses', report.expenses),
        metric('Profit', report.profit),
        if (owner)
          button('Close day', () => go('/close'), icon: Icons.lock_clock),
        heading('Sales'),
        if (list(d, 'sales').isEmpty) const Text('No sales today.'),
        for (final s in list(d, 'sales'))
          Card(
            child: ListTile(
              title: Text('${rupees(s['total'] as int)} · ${s['payment']}'),
              subtitle: Text(
                s['voided_at'] == null
                    ? '${s['role']} · ${s['note']}'
                    : 'Voided · ${s['void_reason']}',
              ),
              trailing: s['voided_at'] == null
                  ? IconButton(
                      tooltip: 'Void sale',
                      icon: const Icon(Icons.block),
                      onPressed: () =>
                          run(() => voidEntry('sales', s['id'] as int)),
                    )
                  : null,
            ),
          ),
        heading('Expenses'),
        for (final e in list(d, 'expenses'))
          expenseTile(e, const [], d['today'] as String, edit: false),
      ],
    );
  }

  Widget expenseTile(
    Map<String, dynamic> e,
    List<Map<String, dynamic>> cats,
    String today, {
    bool edit = true,
  }) => Card(
    child: ListTile(
      title: Text('${e['category_name']} · ${rupees(e['amount'] as int)}'),
      subtitle: Text(
        "${e['day']} · ${e['payment']} · ${e['voided_at'] == null ? (e['note'] ?? '') : 'Voided: ${e['void_reason']}'}",
      ),
      trailing: e['voided_at'] != null
          ? null
          : PopupMenuButton<String>(
              onSelected: (v) => run(
                () => v == 'Edit'
                    ? editExpense(e, cats, today)
                    : voidEntry('expenses', e['id'] as int),
              ),
              itemBuilder: (_) => [
                if (edit)
                  const PopupMenuItem(value: 'Edit', child: Text('Edit')),
                const PopupMenuItem(value: 'Void', child: Text('Void')),
              ],
            ),
    ),
  );
  Widget expensesPage(Map<String, dynamic> d) {
    final cats = list(d, 'categories');
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        button(
          'Add expense',
          () => run(() => editExpense(null, cats, d['today'] as String)),
          icon: Icons.add,
        ),
        for (final e in list(d, 'expenses'))
          expenseTile(e, cats, d['today'] as String),
      ],
    );
  }

  Future<void> chooseCloseDate(String today) async {
    final f = await fields('Select business date', [
      FieldSpec('day', 'Date', date: true, value: closeDate ?? today),
    ]);
    if (f != null) closeDate = f['day'];
  }

  Future<void> shareSummary(Map<String, dynamic> d) async {
    final r = d['report'] as Report;
    final close = list(d, 'close').firstOrNull;
    final text = [
      "${(d['settings'] as Map)['business']} · ${r.from}",
      'Sales: ${rupees(r.sales)}',
      for (final s in r.sections) "${s['label']}: ${rupees(s['n'] as int)}",
      'Expenses: ${rupees(r.expenses)}',
      'Profit: ${rupees(r.profit)}',
      if (close != null)
        "Cash difference: ${rupees(close['difference'] as int)}",
    ].join('\n');
    await external(() => SharePlus.instance.share(ShareParams(text: text)));
  }

  Widget closePage(Map<String, dynamic> d) {
    final r = d['report'] as Report;
    final close = list(d, 'close').firstOrNull;
    final locked = close != null && close['reopened'] == 0;
    final cash = list(d, 'cash').single['n'] as int;
    final exp = list(d, 'cashExp').single['n'] as int;
    final opening = locked
        ? close['opening'] as int
        : int.parse((d['settings'] as Map)['opening'] as String);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        button(
          'Date · ${r.from}',
          () => run(() => chooseCloseDate(d['today'] as String)),
          icon: Icons.calendar_today,
        ),
        metric('Opening cash', opening),
        metric('Cash sales', cash),
        metric('UPI sales', r.sales - cash),
        metric('Cash expenses', exp),
        metric('Expected cash', expectedCash(opening, cash, exp)),
        if (locked) ...[
          metric('Counted cash', close['counted'] as int),
          metric('Difference', close['difference'] as int),
          button(
            'Reopen day',
            () => run(() async {
              if (await confirmAction(
                context,
                'Reopen day',
                'Allow changes to this business date?',
              ))
                await db.reopen(r.from, role);
            }),
          ),
        ] else
          button(
            'Count cash and close',
            () => run(() => closeDay(d)),
            icon: Icons.lock,
          ),
        button(
          'Share summary',
          () => run(() => shareSummary(d)),
          icon: Icons.share,
        ),
      ],
    );
  }

  Future<void> customRange() async {
    final f = await fields('Report dates', [
      FieldSpec(
        'from',
        'From',
        date: true,
        value: from ?? isoDate(DateTime.now()),
      ),
      FieldSpec('to', 'To', date: true, value: to ?? isoDate(DateTime.now())),
    ]);
    if (f == null) return;
    if (f['from']!.compareTo(f['to']!) > 0)
      throw StateError('Start date must be before end date.');
    from = f['from'];
    to = f['to'];
    period = 'Custom';
  }

  Future<void> exportReport(Report r, bool pdf) async {
    final opts = await showReportExportSheet(
      context,
      initialPdf: pdf,
      hasHours: true,
      defaultTitle: 'TrackSwift | ${r.from} to ${r.to}',
    );
    if (opts == null || !mounted) return;
    final name = 'report-${r.from}-${r.to}';
    final header = opts.title.isEmpty
        ? 'TrackSwift | ${r.from} to ${r.to}'
        : opts.title;
    if (opts.pdf) {
      final lines = <String>[
        header,
        '${r.from} to ${r.to} · Cash basis',
        if (opts.includePnl) ...[
          '',
          'Profit & Loss',
          'Sales: ${rupees(r.sales)}',
          'Expenses: ${rupees(r.expenses)}',
          'Profit: ${rupees(r.profit)}',
          'Gross profit: ${rupees(r.gross)}',
          'Net margin: ${r.margin}',
          'Previous period sales: ${rupees(r.previous)}',
          'Month to date sales: ${rupees(r.monthSales)}',
          'Previous month sales: ${rupees(r.previousMonth)}',
          '',
          'Sales by section',
          for (final row in r.sections)
            '${row['label']}: ${rupees(row['n'] as int)}',
        ],
        if (opts.includePayments) ...[
          '',
          'Payment split',
          for (final row in r.payments)
            '${row['label']}: ${rupees(row['n'] as int)}',
        ],
        if (opts.includeTopItems) ...[
          '',
          'Top items',
          for (final row in r.top)
            '${row['label']} x ${row['qty']}: ${rupees(row['n'] as int)}',
        ],
        if (opts.includeHours) ...[
          '',
          'Busiest hours (India time)',
          for (final row in r.hours) '${row['label']}: ${row['qty']} sales',
        ],
        if (opts.includeDaily) ...[
          '',
          'Daily sales',
          for (final row in r.daily)
            '${row['label']}: ${rupees(row['n'] as int)}',
        ],
      ];
      await external(() => shareFiles({'$name.pdf': reportPdf(lines)}));
    } else {
      await external(
        () => shareFiles({
          '$name.csv': utf8.encode(
            csvRows([
              ['Report', header, r.from, r.to],
              ['Basis', 'Cash'],
              if (opts.includePnl) ...[
                ['Sales (paise)', r.sales],
                ['Expenses (paise)', r.expenses],
                ['Profit (paise)', r.profit],
                ['Gross profit (paise)', r.gross],
                ['Net margin', r.margin],
                ['Previous sales (paise)', r.previous],
                ['Selected month to date (paise)', r.monthSales],
                ['Previous calendar month (paise)', r.previousMonth],
                [],
                ['Section', 'Sales (paise)'],
                for (final row in r.sections) [row['label'], row['n']],
              ],
              if (opts.includePayments) ...[
                [],
                ['Payment', 'Sales (paise)'],
                for (final row in r.payments) [row['label'], row['n']],
              ],
              if (opts.includeTopItems) ...[
                [],
                ['Item', 'Quantity', 'Sales (paise)'],
                for (final row in r.top) [row['label'], row['qty'], row['n']],
              ],
              if (opts.includeHours) ...[
                [],
                ['Hour', 'Sales count'],
                for (final row in r.hours) [row['label'], row['qty']],
              ],
              if (opts.includeDaily) ...[
                [],
                ['Day', 'Sales (paise)'],
                for (final row in r.daily) [row['label'], row['n']],
              ],
            ]),
          ),
        }),
      );
    }
  }

  Widget reportsPage(Map<String, dynamic> d) {
    final r = d['report'] as Report;
    final dailyPoints = [
      for (final e in r.daily)
        TrackDailyPoint(e['label'].toString(), e['n'] as int),
    ];
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final p in ['Day', 'Month', 'Quarter', 'Year', 'Custom'])
              ChoiceChip(
                label: Text(p),
                selected: period == p,
                onSelected: (_) {
                  if (p == 'Custom') {
                    run(customRange);
                  } else {
                    setState(() => period = p);
                    refresh();
                  }
                },
              ),
          ],
        ),
        heading('${r.from} to ${r.to}'),
        const Text('Cash basis · India business dates'),
        TrackPnlCard(
          salesMinor: r.sales,
          expensesMinor: r.expenses,
          grossMinor: r.gross,
          formatMoney: rupees,
        ),
        const TrackSectionHeader('Daily sales'),
        TrackSalesChart(points: dailyPoints, formatMoney: rupees),
        const TrackSectionHeader('Period comparisons'),
        metric('Previous period sales', r.previous),
        metric('Selected month to date', r.monthSales),
        metric('Previous calendar month', r.previousMonth),
        const TrackSectionHeader('Sales by section'),
        for (final s in r.sections) metric(s['label'] as String, s['n'] as int),
        const TrackSectionHeader('Payment split'),
        if (r.payments.isEmpty) const Text('No sales in this period.'),
        for (final s in r.payments)
          TrackShareRow(
            label: s['label'] as String,
            amountText: rupees(s['n'] as int),
            share: r.sales <= 0 ? 0 : (s['n'] as int) / r.sales,
          ),
        const TrackSectionHeader('Top items'),
        if (r.top.isEmpty) const Text('No sales in this period.'),
        for (final s in r.top)
          TrackShareRow(
            label: s['label'] as String,
            subtitle: '${s['qty']} sold',
            amountText: rupees(s['n'] as int),
            share: r.sales <= 0 ? 0 : (s['n'] as int) / r.sales,
          ),
        const TrackSectionHeader('Busiest hours'),
        for (final s in r.hours)
          TrackListRow(
            child: ListTile(
              title: Text("${s['label']}:00 IST"),
              trailing: Text("${s['qty']} sales"),
            ),
          ),
        const SizedBox(height: 16),
        button(
          'Export PDF report',
          () => run(() => exportReport(r, true)),
          icon: Icons.picture_as_pdf,
        ),
        button(
          'Export CSV report',
          () => run(() => exportReport(r, false)),
          icon: Icons.table_chart,
        ),
      ],
    );
  }

  Future<void> restore() async {
    final backup = await external(pickBackup);
    if (backup == null || !mounted) return;
    final t = backup['tables'] as Map;
    final preview =
        'Created: ${backup['created'] ?? 'Unknown'}\n'
        '${(t['sales'] as List).length} sales, ${(t['expenses'] as List).length} expenses, '
        '${(t['items'] as List).length} items. Current ledger data will be replaced. A safety copy will be saved on this phone.';
    if (!await confirmAction(context, 'Restore backup', preview)) return;
    await restoreBackup(db, backup);
  }

  Widget settingsPage(Map<String, dynamic> d) {
    final s = (d['settings'] as Map).cast<String, String>();
    final last = DateTime.tryParse(s['last_backup'] ?? '');
    final reminder = last == null || DateTime.now().difference(last).inDays > 7;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        heading('Business'),
        button(
          'Business settings',
          () => run(() => settings(s)),
          icon: Icons.store,
        ),
        button('Change PINs', () => run(changePin), icon: Icons.pin),
        button(
          widget.lock.biometricEnabled
              ? 'Turn off biometric unlock'
              : 'Enable biometric unlock',
          () => run(() async {
            await widget.lock.biometric(enable: !widget.lock.biometricEnabled);
            if (widget.lock.message != null)
              throw StateError(widget.lock.message!);
          }),
          icon: Icons.fingerprint,
        ),
        heading('Backup and restore'),
        Text(
          last == null
              ? 'No backup shared yet.'
              : 'Last backup shared: ${isoDate(last.toLocal())}',
        ),
        if (reminder) const Text('Please share a backup to a safe place.'),
        button(
          'Share backup and CSV files',
          () => run(() => external(() => exportBackup(db))),
          icon: Icons.share,
        ),
        button('Restore backup', () => run(restore), icon: Icons.restore),
        heading('About'),
        button(
          'Audit history',
          () => run(() async {
            final rows = await db.rows(
              'SELECT * FROM audit ORDER BY id DESC LIMIT 500',
            );
            if (!mounted) return;
            await showDialog<void>(
              context: context,
              builder: (c) => AlertDialog(
                title: const Text('Audit history'),
                content: SizedBox(
                  width: 400,
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final r in rows)
                        ListTile(
                          title: Text(
                            "${r['action']} · ${r['entity']} #${r['entity_id']}",
                          ),
                          subtitle: Text(
                            "${r['role']} · ${DateTime.fromMillisecondsSinceEpoch(r['at'] as int).toLocal()} · ${r['detail']}",
                          ),
                        ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(c),
                    child: const Text('Close'),
                  ),
                ],
              ),
            );
          }),
        ),
        button(
          'How to use',
          () => showDialog<void>(
            context: context,
            builder: (c) => AlertDialog(
              title: const Text('How to use'),
              content: const SingleChildScrollView(
                child: Text(
                  'Owner: add items and prices in Items. Set quick buttons for frequent sales.\n\n'
                  'Staff: tap items to add them, choose Cash or UPI, then save. Use Today to review entries. '
                  'Add expenses in Expenses.\n\nOwner: close the day after counting cash. Review Reports and share backups weekly. '
                  'Use the lock button when handing over the phone.',
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(c),
                  child: const Text('Close'),
                ),
              ],
            ),
          ),
        ),
        const ListTile(
          title: Text('TrackSwift'),
          subtitle: Text('Version 1.0.0'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Row(
        children: [
          const BrandMark(size: 36),
          const SizedBox(width: 10),
          Flexible(child: Text(titles[widget.path] ?? 'Close day')),
        ],
      ),
      actions: [
        IconButton(
          tooltip: 'Lock app',
          onPressed: widget.lock.lock,
          icon: const Icon(Icons.lock_outline),
        ),
        IconButton(
          tooltip: 'Menu',
          onPressed: menu,
          icon: const Icon(Icons.menu),
        ),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          if (working) const LinearProgressIndicator(),
          Expanded(
            child: FutureBuilder<Map<String, dynamic>>(
              future: data,
              builder: (context, snapshot) {
                if (snapshot.hasError)
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('Could not load this screen.'),
                        TextButton(
                          onPressed: refresh,
                          child: const Text('Try again'),
                        ),
                      ],
                    ),
                  );
                if (!snapshot.hasData)
                  return const Center(child: CircularProgressIndicator());
                final d = snapshot.data!;
                return switch (widget.path) {
                  '/sell' => sell(d),
                  '/items' => itemsPage(d),
                  '/today' => todayPage(d),
                  '/expenses' => expensesPage(d),
                  '/reports' => reportsPage(d),
                  '/close' => closePage(d),
                  '/settings' => settingsPage(d),
                  _ => const SizedBox.shrink(),
                };
              },
            ),
          ),
        ],
      ),
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: ['/sell', '/today', '/expenses'].contains(widget.path)
          ? ['/sell', '/today', '/expenses'].indexOf(widget.path)
          : 0,
      onDestinationSelected: (i) => go(['/sell', '/today', '/expenses'][i]),
      destinations: const [
        NavigationDestination(icon: Icon(Icons.point_of_sale), label: 'Sell'),
        NavigationDestination(icon: Icon(Icons.today), label: 'Today'),
        NavigationDestination(
          icon: Icon(Icons.receipt_long),
          label: 'Expenses',
        ),
      ],
    ),
  );
}

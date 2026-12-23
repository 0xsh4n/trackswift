import 'dart:async';
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/money.dart';
import '../data/reports.dart';
import '../data/transfer.dart';
import '../ui/brand_mark.dart';
import '../ui/forms.dart';
import '../ui/track_surfaces.dart';
import 'cloud_api.dart';

class CloudHome extends StatefulWidget {
  const CloudHome({
    super.key,
    required this.api,
    required this.member,
    required this.onLogout,
  });
  final CloudApi api;
  final Map<String, dynamic> member;
  final Future<void> Function() onLogout;
  @override
  State<CloudHome> createState() => _CloudHomeState();
}

class _CloudHomeState extends State<CloudHome> {
  CloudApi get api => widget.api;
  late final bool owner = widget.member['role'] == 'owner';
  late final Set<String> perms = (widget.member['permissions'] as List)
      .cast<String>()
      .toSet();
  bool can(String p) => owner || perms.contains(p);
  final cart = <String, int>{};
  String payment = 'Cash';
  String? pendingRequest;
  final pendingPrices = <String, int>{};
  final catalogPrices = <String, int>{};
  String page = '';
  bool busy = false;
  bool storageFailed = false;
  Future<Map<String, dynamic>>? data;
  Timer? timer;
  String? reportFrom, reportTo;
  final pages = const {
    'Sell': 'sell',
    'Today': 'sell',
    'Expenses': 'expenses',
    'Items': 'manage_catalog',
    'Reports': 'reports',
    'Close day': 'close',
    'Team': 'manage_members',
    'Settings': 'settings',
    'Audit': 'audit',
  };
  List<String> get available => [
    for (final e in pages.entries)
      if (can(e.value)) e.key,
  ];
  @override
  void initState() {
    super.initState();
    page = available.firstOrNull ?? '';
    restorePending();
    timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted &&
          !busy &&
          !storageFailed &&
          data != null &&
          pendingRequest == null)
        refresh();
    });
  }

  Future<void> restorePending() async {
    try {
      final raw = await api.readPending();
      if (raw != null && can('sell')) {
        final saved = jsonDecode(raw) as Map<String, dynamic>;
        pendingRequest = saved['id'] as String;
        payment = saved['payment'] as String;
        cart.addAll((saved['cart'] as Map).cast<String, int>());
        pendingPrices.addAll((saved['prices'] as Map).cast<String, int>());
        page = 'Sell';
      }
    } catch (_) {
      if (mounted) setState(() => storageFailed = true);
      return;
    }
    refresh();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  void refresh() {
    if (mounted) setState(() => data = load());
  }

  Future<Map<String, dynamic>> load() async {
    final result = <String, dynamic>{};
    if (await api.membership() == null) {
      throw StateError(
        'Workspace access has been suspended. Sign out and contact your owner.',
      );
    }
    result['company'] = await api.client.from('company').select().maybeSingle();
    result['today'] = await api.client.rpc<String>('business_today');
    if (page == 'Sell' || page == 'Items')
      result['catalog'] = await api.list('catalog');
    if (page == 'Sell' && pendingRequest == null) {
      catalogPrices
        ..clear()
        ..addEntries(
          rows(
            result,
            'catalog',
          ).map((r) => MapEntry(r['id'] as String, r['price'] as int)),
        );
    }
    if (page == 'Today') {
      result['sales'] = await api.client
          .from('sales')
          .select()
          .eq('business_date', result['today'] as String)
          .order('created_at', ascending: false);
      if (can('expenses') || can('reports')) {
        result['expenses'] = await api.client
            .from('expenses')
            .select()
            .eq('business_date', result['today'] as String)
            .order('created_at', ascending: false);
      }
    }
    if (page == 'Expenses')
      result['expenses'] = await api.client
          .from('expenses')
          .select()
          .order('created_at', ascending: false)
          .limit(500);
    if (page == 'Team') {
      result['members'] = await api.list('members');
      result['invites'] = await api.list('invites', order: 'created_at');
    }
    if (page == 'Audit')
      result['audit'] = await api.client
          .from('audit')
          .select()
          .order('id', ascending: false)
          .limit(500);
    if (page == 'Reports') {
      final from = reportFrom ?? result['today'] as String;
      final to = reportTo ?? result['today'] as String;
      result['report'] = await api.client.rpc<Map<String, dynamic>>(
        'report_range',
        params: {'first_day': from, 'last_day': to},
      );
      result['from'] = from;
      result['to'] = to;
    }
    if (page == 'Close day')
      result['closes'] = await api.list('day_closes', order: 'business_date');
    return result;
  }

  List<Map<String, dynamic>> rows(Map<String, dynamic> d, String key) =>
      (d[key] as List? ?? []).cast<Map<String, dynamic>>();
  String money(int p, Map<String, dynamic> d) {
    final c = (d['company'] as Map?)?['currency'] as String? ?? 'USD';
    final a = p.abs();
    return (p < 0 ? '-' : '') +
        c +
        ' ' +
        (a ~/ 100).toString() +
        '.' +
        (a % 100).toString().padLeft(2, '0');
  }

  Future<void> run(Future<void> Function() fn) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await fn();
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e is StateError ? e.message : 'Could not complete the action. Check your connection and permissions.',
            ),
          ),
        );
    } finally {
      if (mounted) {
        setState(() => busy = false);
        refresh();
      }
    }
  }

  Future<Map<String, String>?> form(String title, List<FieldSpec> fields) =>
      showFields(context, title, fields);
  void navigate(String p) {
    setState(() {
      page = p;
      data = load();
    });
  }

  Future<void> saveSale() async {
    cart.removeWhere((_, qty) => qty == 0);
    if (cart.isEmpty) return;
    if (pendingRequest == null) {
      final prices = <String, int>{};
      for (final id in cart.keys) {
        final price = catalogPrices[id];
        if (price == null)
          throw StateError(
            'An item is no longer available. Refresh the catalog.',
          );
        prices[id] = price;
      }
      pendingPrices.addAll(prices);
      pendingRequest = requestUuid();
    }
    await api.writePending({
      'id': pendingRequest,
      'payment': payment,
      'cart': cart,
      'prices': pendingPrices,
    });
    await api.sale(cart, payment, pendingRequest!, pendingPrices);
    await api.clearPending();
    cart.clear();
    pendingPrices.clear();
    pendingRequest = null;
    if (mounted)
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Sale saved')));
  }

  Widget action(
    String label,
    Future<void> Function() fn, {
    IconData icon = Icons.add,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: OutlinedButton.icon(
      onPressed: busy ? null : () => run(fn),
      icon: Icon(icon),
      label: Text(label),
    ),
  );
  String decimal(int p) =>
      (p ~/ 100).toString() + '.' + (p % 100).toString().padLeft(2, '0');
  Future<void> editItem(
    Map<String, dynamic>? item,
    List<Map<String, dynamic>> catalog,
  ) async {
    final f = await form(item == null ? 'Add item' : 'Edit item', [
      FieldSpec('name', 'Item name', value: item?['name'] as String? ?? ''),
      FieldSpec(
        'category',
        'Category',
        value: item?['category'] as String? ?? 'General',
      ),
      FieldSpec(
        'price',
        'Price',
        number: true,
        value: item == null ? '' : decimal(item['price'] as int),
      ),
      FieldSpec(
        'pinned',
        'Quick button',
        options: const ['Yes', 'No'],
        value: item?['pinned'] == false ? 'No' : 'Yes',
      ),
      FieldSpec(
        'active',
        'Active',
        options: const ['Yes', 'No'],
        value: item?['active'] == false ? 'No' : 'Yes',
      ),
    ]);
    if (f == null) return;
    final price = parseRupees(f['price']!);
    if (price == null || price <= 0) throw StateError('Enter a valid price.');
    var parts = (item?['components'] as List? ?? [])
        .cast<Map<String, dynamic>>();
    if (item == null || parts.isNotEmpty) {
      final type = item == null
          ? await form('Item type', [
              const FieldSpec('type', 'Type', options: ['Single', 'Bundle']),
            ])
          : null;
      if (item == null && type == null) return;
      if (parts.isNotEmpty || type?['type'] == 'Bundle') {
        final singles = catalog
            .where(
              (c) =>
                  (c['components'] as List).isEmpty &&
                  c['active'] == true &&
                  c['id'] != item?['id'],
            )
            .toList();
        if (singles.isEmpty) throw StateError('Add a single item first.');
        final qty = await form('Bundle quantities', [
          for (final s in singles)
            FieldSpec(
              s['id'] as String,
              s['name'] as String,
              number: true,
              value:
                  (parts.where((p) => p['id'] == s['id']).firstOrNull?['qty'] ??
                          0)
                      .toString(),
            ),
        ]);
        if (qty == null) return;
        parts = [];
        for (final s in singles) {
          final n = int.tryParse(qty[s['id']]!);
          if (n == null || n < 0 || n > 999)
            throw StateError('Use quantities from 0 to 999.');
          if (n > 0) parts.add({'id': s['id'], 'qty': n});
        }
        if (parts.isEmpty) throw StateError('Select at least one component.');
      }
    }
    await api.rpc('save_catalog', {
      'i': item?['id'],
      'n': f['name'],
      'c': f['category'],
      'p': price,
      'parts': parts,
      'pin': f['pinned'] == 'Yes',
      'enabled': f['active'] == 'Yes',
    });
  }

  Future<void> expense() async {
    final f = await form('Add expense', [
      const FieldSpec('amount', 'Amount', number: true),
      const FieldSpec('category', 'Category'),
      const FieldSpec('payment', 'Payment', options: ['Cash', 'Card', 'Other']),
      const FieldSpec('note', 'Note', optional: true),
    ]);
    if (f == null) return;
    final p = parseRupees(f['amount']!);
    if (p == null || p <= 0) throw StateError('Enter a valid amount.');
    await api.rpc('record_expense', {
      'amount_value': p,
      'cat': f['category'],
      'pay': f['payment'],
      'memo': f['note'],
    });
  }

  Future<void> voidEntry(String kind, String id) async {
    final f = await form('Void ' + kind, [const FieldSpec('reason', 'Reason')]);
    if (f != null)
      await api.rpc('void_record', {
        'kind': kind,
        'i': id,
        'reason': f['reason'],
      });
  }

  Future<void> closeDay(Map<String, dynamic> d) async {
    final f = await form('Close ' + d['today'].toString(), [
      const FieldSpec('opening', 'Opening cash', number: true, value: '0'),
      const FieldSpec('counted', 'Counted cash', number: true),
    ]);
    if (f == null) return;
    final a = parseRupees(f['opening']!), b = parseRupees(f['counted']!);
    if (a == null || b == null) throw StateError('Enter valid cash amounts.');
    await api.rpc('close_day', {
      'd': d['today'],
      'opening_cash': a,
      'counted_cash': b,
    });
  }

  Future<void> invite() async {
    final f = await form('Invite member', [
      const FieldSpec('email', 'Email'),
      const FieldSpec('role', 'Role', options: ['staff', 'manager', 'owner']),
    ]);
    if (f == null) return;
    final role = f['role']!;
    final permissions = await choosePermissions(
      roleDefaults[role]!.toSet(),
      role,
    );
    if (permissions != null) await api.invite(f['email']!, role, permissions);
  }

  Future<List<String>?> choosePermissions(Set<String> initial, String role) =>
      showDialog<List<String>>(
        context: context,
        builder: (c) {
          final selected = {...initial};
          return StatefulBuilder(
            builder: (c, setDialog) => AlertDialog(
              title: const Text('Permissions'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final p in permissionNames)
                      CheckboxListTile(
                        title: Text(p.replaceAll('_', ' ')),
                        value: role == 'owner' || selected.contains(p),
                        onChanged: role == 'owner'
                            ? null
                            : (v) => setDialog(() {
                                if (v == true)
                                  selected.add(p);
                                else
                                  selected.remove(p);
                              }),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(c),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(c, selected.toList()),
                  child: const Text('Continue'),
                ),
              ],
            ),
          );
        },
      );
  Future<void> editMember(Map<String, dynamic> m) async {
    final f = await form('Edit access', [
      FieldSpec(
        'role',
        'Role',
        options: const ['staff', 'manager', 'owner'],
        value: m['role'] as String,
      ),
      FieldSpec(
        'active',
        'Access',
        options: const ['Active', 'Suspended'],
        value: m['active'] == true ? 'Active' : 'Suspended',
      ),
    ]);
    if (f == null) return;
    final role = f['role']!;
    final p = await choosePermissions(
      (m['permissions'] as List).cast<String>().toSet(),
      role,
    );
    if (p != null)
      await api.rpc('update_member', {
        'id': m['user_id'],
        'r': role,
        'perms': p,
        'enabled': f['active'] == 'Active',
      });
  }

  Future<void> editCompany(Map<String, dynamic> d) async {
    final c = d['company'] as Map? ?? {};
    final f = await form('Company settings', [
      FieldSpec('name', 'Company name', value: c['name'] as String? ?? ''),
      FieldSpec(
        'currency',
        'Currency code',
        value: c['currency'] as String? ?? 'USD',
      ),
      FieldSpec('tz', 'Time zone', value: c['timezone'] as String? ?? 'UTC'),
      FieldSpec(
        'start',
        'Day start in minutes after midnight',
        number: true,
        value: (c['day_start'] ?? 240).toString(),
      ),
    ]);
    if (f == null) return;
    final start = int.tryParse(f['start']!);
    if (start == null || start < 0 || start > 1439)
      throw StateError('Enter a day start from 0 to 1439.');
    await api.rpc('save_company', {
      'n': f['name'],
      'cur': f['currency']!.toUpperCase(),
      'tz': f['tz'],
      'start_min': start,
    });
  }

  Future<void> range(Map<String, dynamic> d) async {
    final f = await form('Report dates', [
      FieldSpec(
        'from',
        'From',
        date: true,
        value: reportFrom ?? d['today'] as String,
      ),
      FieldSpec(
        'to',
        'To',
        date: true,
        value: reportTo ?? d['today'] as String,
      ),
    ]);
    if (f == null) return;
    if (f['from']!.compareTo(f['to']!) > 0)
      throw StateError('Choose a valid range.');
    reportFrom = f['from'];
    reportTo = f['to'];
  }

  Future<void> export(Map<String, dynamic> d, bool pdf) async {
    final r = d['report'] as Map;
    final lines = [
      'TrackSwift ' + d['from'].toString() + ' to ' + d['to'].toString(),
      'Cash basis',
      'Sales: ' + money(r['sales'] as int, d),
      'Expenses: ' + money(r['expenses'] as int, d),
      'Profit: ' + money((r['sales'] as int) - (r['expenses'] as int), d),
      'Top items',
      for (final x in r['top'] as List)
        x['name'].toString() +
            ' x ' +
            x['qty'].toString() +
            ': ' +
            money(x['total'] as int, d),
    ];
    if (pdf) {
      await shareFiles({'trackswift-report.pdf': reportPdf(lines)});
    } else {
      await shareFiles({
        'trackswift-report.csv': utf8.encode(
          csvRows([
            ['From', d['from'], 'To', d['to']],
            ['Sales (minor units)', r['sales']],
            ['Expenses (minor units)', r['expenses']],
            ['Item', 'Quantity', 'Sales (minor units)'],
            for (final x in r['top'] as List) [x['name'], x['qty'], x['total']],
            ['Day', 'Sales (minor units)'],
            for (final x in r['daily'] as List) [x['day'], x['total']],
          ]),
        ),
      });
    }
  }

  Widget content(Map<String, dynamic> d) {
    final catalog = rows(d, 'catalog');
    final children = <Widget>[];
    void add(Widget w) => children.add(w);
    if (page == 'Sell') {
      final items = catalog.where((i) => i['active'] == true).toList()
        ..sort((a, b) {
          final pinned =
              (b['pinned'] == true ? 1 : 0) - (a['pinned'] == true ? 1 : 0);
          if (pinned != 0) return pinned;
          final category = a['category'].toString().compareTo(
            b['category'].toString(),
          );
          return category != 0
              ? category
              : a['name'].toString().compareTo(b['name'].toString());
        });
      if (items.isEmpty)
        add(
          TrackEmptyState(
            title: 'No active items',
            description: 'Add an item to your catalog before recording a sale.',
            action: can('manage_catalog')
                ? FilledButton(
                    onPressed: () => navigate('Items'),
                    child: const Text('Open items'),
                  )
                : null,
          ),
        );
      for (final i in items) {
        final id = i['id'] as String;
        final qty = cart[id] ?? 0;
        add(
          TrackListRow(
            child: ListTile(
              selected: qty > 0,
              selectedTileColor: Theme.of(context)
                  .colorScheme
                  .surfaceContainerLow,
              onTap: pendingRequest != null || qty >= 999
                  ? null
                  : () => setState(() => cart[id] = qty + 1),
              leading: i['pinned'] == true
                  ? const Icon(Icons.push_pin_outlined)
                  : null,
              title: Text(i['name'] as String),
              subtitle: Text(
                i['category'].toString() + ' · ' + money(i['price'] as int, d),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Remove one',
                    onPressed: pendingRequest != null || qty == 0
                        ? null
                        : () => setState(() => cart[id] = qty - 1),
                    icon: const Icon(Icons.remove),
                  ),
                  Text(qty.toString()),
                  IconButton(
                    tooltip: 'Add one',
                    onPressed: pendingRequest != null || qty >= 999
                        ? null
                        : () => setState(() => cart[id] = qty + 1),
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
            ),
          ),
        );
      }
    } else if (page == 'Items') {
      add(action('Add item or bundle', () => editItem(null, catalog)));
      for (final i in catalog) {
        add(
          TrackListRow(
            child: ListTile(
              title: Text(i['name'] as String),
              subtitle: Text(
                i['category'].toString() +
                    ' · ' +
                    money(i['price'] as int, d) +
                    (i['active'] == true ? '' : ' · Inactive'),
              ),
              trailing: IconButton(
                tooltip: 'Edit item',
                icon: const Icon(Icons.edit),
                onPressed: busy ? null : () => run(() => editItem(i, catalog)),
              ),
            ),
          ),
        );
      }
    } else if (page == 'Today' || page == 'Expenses') {
      if (page == 'Expenses') add(action('Add expense', expense));
      if (page == 'Today') {
        add(
          Text(
            d['today'].toString(),
            style: Theme.of(context).textTheme.titleLarge,
          ),
        );
        for (final s in rows(d, 'sales')) {
          add(recordTile('sale', s, money(s['total'] as int, d)));
        }
      }
      for (final e in rows(d, 'expenses')) {
        add(
          recordTile(
            'expense',
            e,
            e['category'].toString() + ' · ' + money(e['amount'] as int, d),
          ),
        );
      }
      if (children.isEmpty) add(const Text('No entries yet.'));
    } else if (page == 'Reports') {
      final r = d['report'] as Map;
      add(action('Choose dates', () => range(d), icon: Icons.calendar_today));
      add(Text(d['from'].toString() + ' to ' + d['to'].toString()));
      add(const Text('Cash basis'));
      add(
        TrackReportSummary(
          sales: money(r['sales'] as int, d),
          expenses: money(r['expenses'] as int, d),
          profit: money((r['sales'] as int) - (r['expenses'] as int), d),
        ),
      );
      for (final x in r['payments'] as List) {
        add(
          ListTile(
            title: Text(x['payment'].toString()),
            trailing: Text(money(x['total'] as int, d)),
          ),
        );
      }
      for (final x in r['top'] as List) {
        add(
          ListTile(
            title: Text(x['name'].toString()),
            trailing: Text(money(x['total'] as int, d)),
          ),
        );
      }
      add(
        action('Share PDF', () => export(d, true), icon: Icons.picture_as_pdf),
      );
      add(action('Share CSV', () => export(d, false), icon: Icons.table_chart));
    } else if (page == 'Close day') {
      add(
        action(
          'Count cash and close today',
          () => closeDay(d),
          icon: Icons.lock,
        ),
      );
      for (final c in rows(d, 'closes')) {
        add(
          ListTile(
            title: Text(c['business_date'].toString()),
            subtitle: Text(
              'Difference: ' +
                  money((c['counted'] as int) - (c['expected'] as int), d),
            ),
            trailing: c['reopened'] == true
                ? const Text('Open')
                : TextButton(
                    onPressed: () => run(
                      () => api.rpc('reopen_day', {'d': c['business_date']}),
                    ),
                    child: const Text('Reopen'),
                  ),
          ),
        );
      }
    } else if (page == 'Team') {
      if (owner) add(action('Invite by email', invite, icon: Icons.person_add));
      for (final m in rows(d, 'members')) {
        add(
          ListTile(
            title: Text(m['email'].toString()),
            subtitle: Text(
              m['role'].toString() +
                  (m['active'] == true ? '' : ' · Suspended'),
            ),
            trailing: owner && m['user_id'] != api.client.auth.currentUser?.id
                ? IconButton(
                    onPressed: () => run(() => editMember(m)),
                    icon: const Icon(Icons.edit),
                  )
                : null,
          ),
        );
      }
      for (final i in rows(d, 'invites')) {
        if (i['accepted_at'] == null)
          add(
            ListTile(
              title: Text(i['email'].toString()),
              subtitle: const Text('Invite pending'),
            ),
          );
      }
    } else if (page == 'Settings') {
      final companyId = (d['company'] as Map?)?['slug'] as String?;
      if (companyId != null)
        add(
          ListTile(
            title: const Text('Company ID'),
            subtitle: Text('@' + companyId),
            trailing: IconButton(
              tooltip: 'Copy company ID',
              icon: const Icon(Icons.copy),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: companyId));
                if (mounted)
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Company ID copied')),
                  );
              },
            ),
          ),
        );
      add(
        action('Company settings', () => editCompany(d), icon: Icons.settings),
      );
    } else if (page == 'Audit') {
      for (final a in rows(d, 'audit')) {
        add(
          ListTile(
            title: Text(
              a['action'].toString() + ' · ' + a['entity'].toString(),
            ),
            subtitle: Text(a['at'].toString() + ' · ' + a['actor'].toString()),
          ),
        );
      }
    }
    return ListView(padding: const EdgeInsets.all(16), children: children);
  }

  Widget recordTile(String kind, Map<String, dynamic> r, String label) =>
      TrackListRow(
        child: ListTile(
          title: Text(label),
          subtitle: Text(
            r['void_at'] == null ? r['payment'].toString() : 'Voided',
          ),
          trailing: r['void_at'] == null
              ? IconButton(
                  tooltip: 'Void',
                  icon: const Icon(Icons.block),
                  onPressed: busy
                      ? null
                      : () => run(() => voidEntry(kind, r['id'] as String)),
                )
              : null,
        ),
      );
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Row(
        children: [
          const BrandMark(size: 36),
          const SizedBox(width: 10),
          Flexible(child: Text(page)),
        ],
      ),
      actions: [
        Builder(
          builder: (c) => IconButton(
            tooltip: 'Workspace menu',
            onPressed: () => Scaffold.of(c).openDrawer(),
            icon: const Icon(Icons.menu),
          ),
        ),
        IconButton(
          tooltip: 'Refresh',
          onPressed: refresh,
          icon: const Icon(Icons.refresh),
        ),
        IconButton(
          tooltip: 'Sign out',
          onPressed: busy ? null : widget.onLogout,
          icon: const Icon(Icons.logout),
        ),
      ],
    ),
    drawer: Drawer(
      child: SafeArea(
        child: ListView(
          children: [
            const ListTile(leading: BrandMark(), title: Text('TrackSwift')),
            for (final p in available)
              ListTile(
                title: Text(p),
                selected: page == p,
                onTap: () {
                  Navigator.pop(context);
                  navigate(p);
                },
              ),
          ],
        ),
      ),
    ),
    body: SafeArea(
      child: Column(
        children: [
          if (busy) const LinearProgressIndicator(),
          if (storageFailed)
            Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Could not read the pending sale. Check device storage.',
                    ),
                    TextButton(
                      onPressed: () {
                        setState(() => storageFailed = false);
                        restorePending();
                      },
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
          if (!storageFailed)
            Expanded(
              child: FutureBuilder<Map<String, dynamic>>(
                future: data,
                builder: (context, s) {
                  if (s.hasError)
                    return Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'Could not load workspace. Check your connection.',
                          ),
                          TextButton(
                            onPressed: refresh,
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    );
                  if (!s.hasData)
                    return const Center(child: CircularProgressIndicator());
                  return content(s.data!);
                },
              ),
            ),
          if (page == 'Sell' && cart.values.any((n) => n > 0))
            FutureBuilder<Map<String, dynamic>>(
              future: data,
              builder: (context, s) {
                final d = s.data;
                if (d == null) return const SizedBox.shrink();
                var total = 0;
                if (pendingRequest != null) {
                  for (final e in cart.entries)
                    total += (pendingPrices[e.key] ?? 0) * e.value;
                } else {
                  for (final i in rows(d, 'catalog'))
                    total += (i['price'] as int) * (cart[i['id']] ?? 0);
                }
                final colors = Theme.of(context).colorScheme;
                return DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerLow,
                    border: Border(
                      top: BorderSide(color: colors.outlineVariant),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Sale total',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            Flexible(
                              child: Text(
                                money(total, d),
                                textAlign: TextAlign.end,
                                style: Theme.of(context).textTheme.headlineSmall
                                    ?.copyWith(color: colors.primary),
                              ),
                            ),
                          ],
                        ),
                        SegmentedButton<String>(
                          segments: const [
                            ButtonSegment(value: 'Cash', label: Text('Cash')),
                            ButtonSegment(value: 'Card', label: Text('Card')),
                            ButtonSegment(value: 'Other', label: Text('Other')),
                          ],
                          selected: {payment},
                          onSelectionChanged: pendingRequest != null
                              ? null
                              : (v) => setState(() => payment = v.first),
                        ),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: busy ? null : () => run(saveSale),
                            child: Text(
                              pendingRequest == null
                                  ? 'Save sale'
                                  : 'Retry sale',
                            ),
                          ),
                        ),
                        if (pendingRequest != null && !busy)
                          TextButton(
                            onPressed: () async {
                              if (await confirmAction(
                                context,
                                'Discard pending sale',
                                'Check Today first. The server may have saved this sale.',
                              )) {
                                await api.clearPending();
                                if (mounted)
                                  setState(() {
                                    cart.clear();
                                    pendingPrices.clear();
                                    pendingRequest = null;
                                  });
                              }
                            },
                            child: const Text('Discard after checking Today'),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    ),
  );
}

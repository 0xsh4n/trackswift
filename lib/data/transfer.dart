import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import 'ledger.dart';
import 'reports.dart';

Future<void> shareFiles(Map<String, List<int>> files) async {
  await SharePlus.instance.share(
    ShareParams(
      files: [
        for (final e in files.entries)
          XFile.fromData(
            Uint8List.fromList(e.value),
            mimeType: e.key.endsWith('.pdf')
                ? 'application/pdf'
                : e.key.endsWith('.csv')
                ? 'text/csv'
                : 'application/json',
          ),
      ],
      fileNameOverrides: files.keys.toList(),
    ),
  );
}

Future<void> exportBackup(Ledger db) async {
  final data = await db.backup();
  final sales = await db.rows(
    'SELECT id,day,at,payment,note,total,role,voided_at,void_reason FROM sales ORDER BY id',
  );
  final expenses = await db.rows(
    'SELECT e.id,e.day,e.at,c.name category,e.section,e.payment,e.note,e.amount,e.role,e.voided_at,e.void_reason FROM expenses e JOIN categories c ON c.id=e.category ORDER BY e.id',
  );
  String sheet(List<Map<String, dynamic>> rows, List<String> columns) =>
      csvRows([
        columns,
        for (final r in rows) [for (final c in columns) r[c]],
      ]);
  final saleCols = [
    'id',
    'day',
    'at',
    'payment',
    'note',
    'total',
    'role',
    'voided_at',
    'void_reason',
  ];
  final expenseCols = [
    'id',
    'day',
    'at',
    'category',
    'section',
    'payment',
    'note',
    'amount',
    'role',
    'voided_at',
    'void_reason',
  ];
  final result = await SharePlus.instance.share(
    ShareParams(
      files: [
        XFile.fromData(
          utf8.encode(jsonEncode(data)),
          mimeType: 'application/json',
        ),
        XFile.fromData(
          utf8.encode(sheet(sales, saleCols)),
          mimeType: 'text/csv',
        ),
        XFile.fromData(
          utf8.encode(sheet(expenses, expenseCols)),
          mimeType: 'text/csv',
        ),
      ],
      fileNameOverrides: [
        'kitchen-backup.json',
        'sales-paise.csv',
        'expenses-paise.csv',
      ],
    ),
  );
  if (result.status == ShareResultStatus.success) {
    await db.updateSettings({
      'last_backup': DateTime.now().toUtc().toIso8601String(),
    });
  }
}

Future<Map<String, dynamic>?> pickBackup() async {
  final file = await FilePicker.pickFile(
    type: FileType.custom,
    allowedExtensions: ['json'],
  );
  if (file == null) return null;
  final size = await file.length();
  if (size == null || size > 50 * 1024 * 1024 || file.path == null)
    throw const FormatException('Backup is too large or unavailable.');
  final data = jsonDecode(await File(file.path!).readAsString());
  if (data is! Map<String, dynamic> ||
      data['version'] != 1 ||
      data['tables'] is! Map) {
    throw const FormatException('Unsupported backup.');
  }
  final source = data['tables'] as Map;
  if (tables.any((t) => source[t] is! List))
    throw const FormatException('Incomplete backup.');
  return data;
}

Future<void> restoreBackup(Ledger db, Map<String, dynamic> data) async {
  final dir = await const MethodChannel('kitchenledger/storage')
      .invokeMethod<String>('directory');
  if (dir == null) throw StateError('Cannot save safety copy.');
  final current = await db.backup();
  final file = File(
    '$dir/safety-${DateTime.now().millisecondsSinceEpoch}.json',
  );
  await file.writeAsString(jsonEncode(current), flush: true);
  await db.restore(data);
}

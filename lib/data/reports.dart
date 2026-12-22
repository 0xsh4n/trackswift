import 'dart:convert';
import 'dart:typed_data';

import 'ledger.dart';
import 'money.dart';

class Report {
  Report(
    this.from,
    this.to,
    this.sales,
    this.expenses,
    this.raw,
    this.sections,
    this.payments,
    this.top,
    this.hours,
    this.daily,
    this.previous,
    this.monthSales,
    this.previousMonth,
  );
  final String from, to;
  final int sales, expenses, raw, previous, monthSales, previousMonth;
  final List<Map<String, dynamic>> sections, payments, top, hours, daily;
  int get profit => sales - expenses;
  int get gross => sales - raw;
  String get margin => sales == 0
      ? '0.0%'
      : '${(profit * 1000 ~/ sales / 10).toStringAsFixed(1)}%';
  List<String> lines() => [
    'TrackSwift | $from to $to',
    'Cash basis',
    'Sales: ${rupees(sales)}',
    'Expenses: ${rupees(expenses)}',
    'Profit: ${rupees(profit)}',
    'Gross profit: ${rupees(gross)}',
    'Net margin: $margin',
    'Previous period sales: ${rupees(previous)}',
    'Month to date sales: ${rupees(monthSales)}',
    'Previous month sales: ${rupees(previousMonth)}',
    '',
    'Sales by section',
    for (final r in sections) '${r['label']}: ${rupees(r['n'] as int)}',
    '',
    'Payment split',
    for (final r in payments) '${r['label']}: ${rupees(r['n'] as int)}',
    '',
    'Top items',
    for (final r in top)
      '${r['label']} x ${r['qty']}: ${rupees(r['n'] as int)}',
    '',
    'Busiest hours (India time)',
    for (final r in hours) '${r['label']}: ${r['qty']} sales',
    '',
    'Daily sales',
    for (final r in daily) '${r['label']}: ${rupees(r['n'] as int)}',
  ];
}

Future<Report> makeReport(Ledger db, String from, String to) async {
  final start = DateTime.parse('${from}T00:00:00Z');
  final end = DateTime.parse('${to}T00:00:00Z');
  if (end.isBefore(start) || end.difference(start).inDays > 3660)
    throw StateError('Choose a valid date range.');
  final previousStart = start.subtract(
    Duration(days: end.difference(start).inDays + 1),
  );
  String date(DateTime d) => d.toIso8601String().substring(0, 10);
  final args = [from, to];
  const valid = 's.day BETWEEN ? AND ? AND s.voided_at IS NULL';
  Future<int> sum(String sql, List<Object> a) async =>
      (await db.rows(sql, a)).single['n'] as int;
  final sales = await sum(
    'SELECT COALESCE(SUM(total),0) n FROM sales s WHERE $valid',
    args,
  );
  final expenses = await sum(
    'SELECT COALESCE(SUM(amount),0) n FROM expenses WHERE day BETWEEN ? AND ? AND voided_at IS NULL',
    args,
  );
  final raw = await sum(
    'SELECT COALESCE(SUM(e.amount),0) n FROM expenses e JOIN categories c ON c.id=e.category WHERE e.day BETWEEN ? AND ? AND e.voided_at IS NULL AND c.raw=1',
    args,
  );
  final sections = await db.rows(
    'SELECT l.section label,SUM(l.price*l.qty) n FROM lines l JOIN sales s ON s.id=l.sale_id WHERE $valid GROUP BY l.section ORDER BY n DESC',
    args,
  );
  final payments = await db.rows(
    'SELECT payment label,SUM(total) n FROM sales s WHERE $valid GROUP BY payment',
    args,
  );
  final top = await db.rows(
    'SELECT l.name label,SUM(l.qty) qty,SUM(l.price*l.qty) n FROM lines l JOIN sales s ON s.id=l.sale_id WHERE $valid GROUP BY l.item_id,l.name ORDER BY n DESC LIMIT 10',
    args,
  );
  final hours = await db.rows(
    "SELECT strftime('%H',s.at/1000,'unixepoch','+330 minutes') label,COUNT(*) qty FROM sales s WHERE $valid GROUP BY label ORDER BY qty DESC LIMIT 10",
    args,
  );
  final daily = await db.rows(
    'SELECT day label,SUM(total) n FROM sales s WHERE $valid GROUP BY day ORDER BY day',
    args,
  );
  final previous = await sum(
    'SELECT COALESCE(SUM(total),0) n FROM sales s WHERE $valid',
    [date(previousStart), date(start.subtract(const Duration(days: 1)))],
  );
  final monthEnd = DateTime.parse('${to.substring(0, 7)}-01T00:00:00Z');
  final prevStart = DateTime.utc(monthEnd.year, monthEnd.month - 1, 1);
  final prevEnd = monthEnd.subtract(const Duration(days: 1));
  const monthSql = 'SELECT COALESCE(SUM(total),0) n FROM sales s WHERE $valid';
  final monthSales = await sum(monthSql, [date(monthEnd), to]);
  final previousMonth = await sum(monthSql, [date(prevStart), date(prevEnd)]);
  return Report(
    from,
    to,
    sales,
    expenses,
    raw,
    sections,
    payments,
    top,
    hours,
    daily,
    previous,
    monthSales,
    previousMonth,
  );
}

String csvCell(Object? value) {
  var s = value?.toString() ?? '';
  // Prevent spreadsheet formula execution when opening user entered text.
  if (value is String && RegExp(r'^[\s]*[=+\-@\t\r]').hasMatch(s)) s = "'$s";
  return '"${s.replaceAll('"', '""')}"';
}

String csvRows(List<List<Object?>> rows) =>
    '\ufeff${rows.map((r) => r.map(csvCell).join(',')).join('\r\n')}';

// A small PDF writer using the standard PDF Helvetica font.
Uint8List reportPdf(List<String> lines) {
  String safe(String s) => s
      .replaceAll('₹', 'INR ')
      .replaceAll(RegExp(r'[^\x20-\x7e]'), '?')
      .replaceAll('\\', '\\\\')
      .replaceAll('(', '\\(')
      .replaceAll(')', '\\)');
  final chunks = <List<String>>[];
  for (var i = 0; i < lines.length; i += 45) {
    chunks.add(lines.sublist(i, i + 45 > lines.length ? lines.length : i + 45));
  }
  if (chunks.isEmpty) chunks.add([]);
  final objects = <String>[
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [${List.generate(chunks.length, (i) => '${4 + i * 2} 0 R').join(' ')}] /Count ${chunks.length} >>',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  ];
  for (var i = 0; i < chunks.length; i++) {
    final stream =
        'BT /F1 11 Tf 48 790 Td 16 TL\n${chunks[i].map((s) => '(${safe(s)}) Tj T*').join('\n')}\nET';
    objects.add(
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 3 0 R >> >> /Contents ${5 + i * 2} 0 R >>',
    );
    objects.add(
      '<< /Length ${ascii.encode(stream).length} >>\nstream\n$stream\nendstream',
    );
  }
  var output = '%PDF-1.4\n';
  final offsets = <int>[0];
  for (var i = 0; i < objects.length; i++) {
    offsets.add(ascii.encode(output).length);
    output += '${i + 1} 0 obj\n${objects[i]}\nendobj\n';
  }
  final xref = ascii.encode(output).length;
  output += 'xref\n0 ${offsets.length}\n0000000000 65535 f \n';
  for (final offset in offsets.skip(1)) {
    output += '${offset.toString().padLeft(10, '0')} 00000 n \n';
  }
  output +=
      'trailer\n<< /Size ${offsets.length} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF';
  return Uint8List.fromList(ascii.encode(output));
}

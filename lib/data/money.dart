String rupees(int paise) {
  final negative = paise < 0;
  final n = paise.abs();
  final whole = (n ~/ 100).toString();
  final groups = <String>[];
  var end = whole.length;
  var size = 3;
  while (end > 0) {
    final start = end > size ? end - size : 0;
    groups.insert(0, whole.substring(start, end));
    end = start;
    size = 2;
  }
  return '${negative ? '-' : ''}₹${groups.join(',')}.${(n % 100).toString().padLeft(2, '0')}';
}

int? parseRupees(String input) {
  final s = input.trim();
  if (!RegExp(r'^\d{1,9}(\.\d{1,2})?$').hasMatch(s)) return null;
  final parts = s.split('.');
  return int.parse(parts[0]) * 100 +
      (parts.length == 1 ? 0 : int.parse(parts[1].padRight(2, '0')));
}

// India has a fixed UTC offset and no daylight saving time.
String businessDay(DateTime instant, int startMinutes) {
  final local = instant.toUtc().add(Duration(minutes: 330 - startMinutes));
  return '${local.year.toString().padLeft(4, '0')}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';
}

DateTime dayBoundary(String day, int startMinutes) =>
    DateTime.parse('${day}T00:00:00Z')
        .add(Duration(minutes: startMinutes - 330));

int expectedCash(int opening, int cashSales, int cashExpenses) =>
    opening + cashSales - cashExpenses;

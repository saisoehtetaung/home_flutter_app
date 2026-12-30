/// Shifts a `yyyy-MM` month key by [delta] calendar months.
String shiftMonthKey(String monthKey, int delta) {
  final parts = monthKey.split('-');
  if (parts.length != 2) {
    throw FormatException('Invalid month key: $monthKey');
  }

  var year = int.parse(parts[0]);
  var month = int.parse(parts[1]) + delta;
  while (month > 12) {
    month -= 12;
    year += 1;
  }
  while (month < 1) {
    month += 12;
    year -= 1;
  }
  return '$year-${month.toString().padLeft(2, '0')}';
}

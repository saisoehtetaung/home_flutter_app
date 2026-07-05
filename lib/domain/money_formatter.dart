import 'package:intl/intl.dart';

/// Formats minor-unit money values for display.
String formatMoney(int amountMinor) {
  final formatter = NumberFormat.currency(symbol: 'MMK ', decimalDigits: 0);
  return formatter.format(amountMinor);
}

/// Formats a transaction date for list and form display.
String formatTransactionDate(DateTime date) {
  return DateFormat('dd MMM yyyy').format(date);
}

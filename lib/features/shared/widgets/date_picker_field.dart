import 'package:flutter/material.dart';

import '../../../domain/money_formatter.dart';

/// Form field that opens a date picker and shows the selected date.
class DatePickerField extends StatelessWidget {
  /// Creates a date picker field.
  const DatePickerField({
    required this.label,
    required this.selectedDate,
    required this.onDateChanged,
    this.enabled = true,
    super.key,
  });

  /// Field label.
  final String label;

  /// Currently selected date.
  final DateTime selectedDate;

  /// Called when the user picks a new date.
  final ValueChanged<DateTime> onDateChanged;

  /// Whether the field can be edited.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: enabled
          ? () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: selectedDate,
                firstDate: DateTime(2020),
                lastDate: DateTime(2100),
              );
              if (picked != null) {
                onDateChanged(picked);
              }
            }
          : null,
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: const Icon(Icons.calendar_today),
        ),
        child: Text(formatTransactionDate(selectedDate)),
      ),
    );
  }
}

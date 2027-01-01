import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../inventory/domain/models.dart';

/// A day's worth of journal entries, newest first.
class DayGroup {
  const DayGroup({
    required this.label,
    required this.day,
    required this.logs,
  });

  final String label;
  final DateTime day;
  final List<ConsumptionLog> logs;
}

/// Splits the journal into days.
///
/// Pure on purpose — the labels ("Today", "Yesterday", then a written date) are
/// the sort of thing that breaks silently at midnight, so they are testable
/// without a phone. `now` exists only so a test can stand at a fixed moment.
List<DayGroup> groupLogsByDay(
  Iterable<ConsumptionLog> logs, {
  DateTime? now,
}) {
  final today = DateUtils.dateOnly(now ?? DateTime.now());
  final buckets = <DateTime, List<ConsumptionLog>>{};
  final sorted = logs.toList()
    ..sort((a, b) => b.loggedAt.compareTo(a.loggedAt));
  for (final log in sorted) {
    final day = DateUtils.dateOnly(log.loggedAt.toLocal());
    buckets.putIfAbsent(day, () => <ConsumptionLog>[]).add(log);
  }
  final days = buckets.keys.toList()..sort((a, b) => b.compareTo(a));
  return [
    for (final day in days)
      DayGroup(
        label: dayLabel(day, today),
        day: day,
        logs: buckets[day]!,
      ),
  ];
}

/// "Today", "Yesterday", then the full weekday and date.
String dayLabel(DateTime day, DateTime today) {
  final back = today.difference(day).inDays;
  if (back == 0) return 'Today';
  if (back == 1) return 'Yesterday';
  return DateFormat('EEEE d MMMM').format(day);
}

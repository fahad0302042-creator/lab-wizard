import 'package:flutter/material.dart';

import '../inventory/domain/models.dart';

/// How much each item has consumed in the last [days] days, by item id.
///
/// Restocks are not consumption and are skipped: adding a bottle to the shelf
/// does not say anything about how fast the last one emptied. Breakage *is*
/// consumption — the beaker is gone either way.
Map<String, double> usageByItem(Iterable<ConsumptionLog> logs, {int days = 21}) {
  final today = DateUtils.dateOnly(DateTime.now());
  final totals = <String, double>{};
  for (final log in logs) {
    if (log.action == InventoryAction.restock) continue;
    final back = today.difference(DateUtils.dateOnly(log.loggedAt)).inDays;
    if (back < 0 || back >= days) continue;
    totals[log.itemId] = (totals[log.itemId] ?? 0) + log.amount;
  }
  return totals;
}

/// One bucket per day, oldest first, for the little bar chart.
List<double> dailyUsage(
  Iterable<ConsumptionLog> logs,
  String itemId, {
  int days = 21,
}) {
  final today = DateUtils.dateOnly(DateTime.now());
  final buckets = List<double>.filled(days, 0);
  for (final log in logs) {
    if (log.itemId != itemId) continue;
    if (log.action == InventoryAction.restock) continue;
    final back = today.difference(DateUtils.dateOnly(log.loggedAt)).inDays;
    if (back < 0 || back >= days) continue;
    buckets[days - 1 - back] += log.amount;
  }
  return buckets;
}

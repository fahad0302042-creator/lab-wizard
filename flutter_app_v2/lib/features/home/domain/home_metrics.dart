import 'dart:math' as math;

import '../../../app/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../inventory/domain/item_view.dart';
import '../../inventory/domain/models.dart';

/// The numbers the Aurora Home screen draws, derived once from the live shelf
/// instead of the mock-up's hard-coded demo arrays.
///
/// Kept free of widgets so the rules can be unit-tested (see
/// `test/home_metrics_test.dart`): stock health, healthy/low/empty counts,
/// the seven-day usage bars and the most-used item.
class HomeMetrics {
  const HomeMetrics({
    required this.health,
    required this.healthy,
    required this.low,
    required this.empty,
    required this.total,
    required this.apparatusCount,
    required this.weekUsage,
    required this.weekLabels,
    required this.mostUsed,
    required this.activity,
    required this.orderedItems,
  });

  /// 0–100: mean of `fill` across every chemical, from [jarMetrics].
  final int health;
  final int healthy;
  final int low;
  final int empty;
  final int total;

  /// How many pieces of apparatus are on the shelf (one per record), not the
  /// sum of their quantities.
  ///
  /// The sum is not trustworthy: a quantity is free text on each record and a
  /// single mistyped or imported row can turn "about a hundred pieces of
  /// glassware" into six figures. Counting the records is a number the shelf
  /// can always stand behind, and the tile detail lists every piece with its
  /// own count so nothing is hidden.
  final int apparatusCount;

  /// Seven values, oldest first, today last: how many log entries were
  /// written each day (consumes and breakages — restocks excluded). Counting
  /// entries rather than summing amounts keeps mL and g from being added into
  /// one meaningless number.
  final List<double> weekUsage;
  final List<String> weekLabels;

  /// The item with the highest share used (1 - fill), or null on an empty
  /// shelf.
  final ItemView? mostUsed;

  /// The newest logs, newest first.
  final List<ConsumptionLog> activity;

  /// Every item, chemicals then apparatus, each paired with its jar metrics —
  /// used by the expandable detail lists so the rules are not re-derived.
  final List<ItemView> orderedItems;

  factory HomeMetrics.from(InventoryState state, {DateTime? now}) {
    final clock = now ?? DateTime.now();
    final chemicals = state.chemicals.map(ItemView.fromChemical).toList();
    final apparatus = state.apparatus.map(ItemView.fromApparatus).toList();
    final all = <ItemView>[...chemicals, ...apparatus];

    var healthy = 0;
    var low = 0;
    var empty = 0;
    for (final item in chemicals) {
      switch (item.metrics.signal) {
        case StockSignal.fine:
          healthy++;
        case StockSignal.order:
          low++;
        case StockSignal.empty:
          empty++;
      }
    }

    final health = chemicals.isEmpty
        ? 0
        : (chemicals.fold<double>(0, (sum, item) => sum + item.metrics.fill) /
                  chemicals.length *
                  100)
              .round();

    final labels = <String>[];
    final usage = List<double>.filled(7, 0);
    for (var i = 0; i < 7; i++) {
      final day = DateTime(clock.year, clock.month, clock.day)
          .subtract(Duration(days: 6 - i));
      labels.add(dayKey(day));
      usage[i] = _usageOn(state.logs, day);
    }

    ItemView? mostUsed;
    var bestShare = -1.0;
    for (final item in all) {
      if (item.quantity <= 0 && item.initialQuantity <= 0) continue;
      final share = 1 - item.metrics.fill;
      if (share > bestShare) {
        bestShare = share;
        mostUsed = item;
      }
    }

    final logs = [...state.logs]
      ..sort((a, b) => b.loggedAt.compareTo(a.loggedAt));

    return HomeMetrics(
      health: health,
      healthy: healthy,
      low: low,
      empty: empty,
      total: chemicals.length,
      apparatusCount: apparatus.length,
      weekUsage: usage,
      weekLabels: labels,
      mostUsed: mostUsed,
      activity: logs.take(12).toList(),
      orderedItems: all,
    );
  }

  /// How many log entries landed on one local day: consume + breakage count
  /// as usage, restock does not. Deliberately a count, not an amount: a day
  /// with 50 mL of acid and 50 g of salt is two entries, never "100".
  static double _usageOn(List<ConsumptionLog> logs, DateTime day) {
    final key = localDayKey(day);
    var count = 0.0;
    for (final log in logs) {
      if (log.action == InventoryAction.restock) continue;
      if (localDayKey(log.loggedAt) == key) count++;
    }
    return count;
  }

  /// Short day key for the weekday initial, e.g. "M" for Monday.
  static String dayKey(DateTime day) =>
      const ['M', 'T', 'W', 'T', 'F', 'S', 'S'][day.weekday - 1];

  /// The busiest value in the week, floored at 1 so a bar never divides by zero.
  double get weekPeak =>
      math.max(1.0, weekUsage.fold<double>(0, math.max)).toDouble();
}

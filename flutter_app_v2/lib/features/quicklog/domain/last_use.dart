import '../../inventory/domain/models.dart';

/// What the bench last did with one item, derived from the log history.
///
/// Kept as a tiny pure type — rather than reading logs inside a widget — so
/// the Quick log card and the shelf row show exactly the same sentence and
/// tests can pin it.
class LastUse {
  const LastUse({required this.amount, required this.action, required this.when});

  /// The amount of the most recent consume/breakage entry.
  final double amount;

  /// The action of that entry (`consume`, `breakage`, or `restock` when it is
  /// the only thing that ever happened to the item).
  final InventoryAction action;

  final DateTime when;

  /// The most recent log for [itemId], preferring a use over a restock unless
  /// no use exists — "last used" should reflect the bench, not the delivery.
  static LastUse? forItem(List<ConsumptionLog> logs, String itemId) {
    ConsumptionLog? use;
    ConsumptionLog? any;
    for (final log in logs) {
      if (log.itemId != itemId) continue;
      if (any == null || log.loggedAt.isAfter(any.loggedAt)) any = log;
      if (log.action != InventoryAction.restock &&
          (use == null || log.loggedAt.isAfter(use.loggedAt))) {
        use = log;
      }
    }
    final pick = use ?? any;
    if (pick == null) return null;
    return LastUse(amount: pick.amount, action: pick.action, when: pick.loggedAt);
  }

  /// "2 d ago" / "3 h ago" / "just now" — short enough for a card footer.
  String ago(DateTime now) {
    final span = now.difference(when);
    if (span.inMinutes < 1) return 'just now';
    if (span.inHours < 1) return '${span.inMinutes} min ago';
    if (span.inHours < 24) return '${span.inHours} h ago';
    return '${span.inDays} d ago';
  }

  /// True when the last use is within [days] — used by the deck ordering.
  bool within(DateTime now, int days) =>
      now.difference(when).inDays <= days && !when.isAfter(now);
}

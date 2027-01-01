/// One line about the outbox, worded so that a refused change is never
/// described as an upload in progress.
///
/// Extracted because a nested ternary inside a widget list is unreadable, and
/// because these three cases need to stay mutually exclusive: an operation past
/// its retry budget is in `stuck`, not in `pending`, so a screen that only
/// checked `pending` would say "everything is uploaded" while holding work that
/// exists nowhere else.
String syncSummary(int pending, int stuck) {
  if (stuck > 0) {
    final plural = stuck == 1 ? 'change has' : 'changes have';
    return '$stuck $plural been refused by the server and not saved. '
        'Check the quantity on this shelf, then log it again \u2014 the '
        'original is kept queued so nothing is lost.';
  }
  if (pending > 0) {
    final plural = pending == 1 ? 'change is' : 'changes are';
    return '$pending $plural still waiting to upload. A private copy of your '
        'shelf is kept on this phone so it still opens without a connection.';
  }
  return 'Everything is uploaded. A private copy of your shelf is kept on '
      'this phone so it still opens without a connection.';
}

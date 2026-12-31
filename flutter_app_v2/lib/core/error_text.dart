import 'dart:async';
import 'dart:io';

/// Turns raw exceptions from Supabase/SQLite into short, human messages.
///
/// Lives in `core` so every surface — sheets, screens, printing — reports
/// failures the same way instead of each growing its own copy.
String friendlyError(Object error) {
  final message = error.toString().replaceFirst(
    RegExp(r'^[A-Za-z]+Exception:\s*'),
    '',
  );
  final lower = message.toLowerCase();
  if (isConnectivityError(error)) {
    return 'You appear to be offline. The change will sync when possible.';
  }
  if (lower.contains('permission') || lower.contains('row-level security')) {
    return 'This account does not have permission to change that item.';
  }
  return message.isEmpty ? 'Something went wrong. Please try again.' : message;
}

/// True when [error] means the phone could not reach the server, as opposed to
/// the server receiving the request and rejecting it.
///
/// Checked by type first so the outbox never burns a retry attempt just because
/// a Supabase/http version changed the wording of its exception messages. The
/// string checks stay as a fallback for wrapped errors whose original type is
/// lost on the way through the client.
bool isConnectivityError(Object error) {
  if (error is SocketException ||
      error is TimeoutException ||
      error is HttpException) {
    return true;
  }
  final lower = error.toString().toLowerCase();
  return lower.contains('socket') ||
      lower.contains('network') ||
      lower.contains('connection') ||
      lower.contains('timed out') ||
      lower.contains('failed host lookup') ||
      lower.contains('clientexception');
}

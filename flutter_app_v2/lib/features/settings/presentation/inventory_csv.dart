import 'package:intl/intl.dart';

import '../../../app/providers.dart';
import '../../inventory/domain/models.dart';

/// The exported sheet, as rows of strings.
///
/// Pure so the escaping can be tested without a share sheet: this file is the
/// only copy of a lab's stock that leaves the app, and a spreadsheet is an
/// interpreter. A cell that starts with `=`, `+`, `-` or `@` is prefixed with an
/// apostrophe so a formula stored as a reagent note cannot run when the file is
/// opened, and inner quotes are doubled so a comma in a name cannot shift every
/// later column.
List<List<String>> inventoryCsvRows(InventoryState state) => [
  const ['type', 'name', 'formula/category', 'quantity', 'unit', 'order level',
    'notes'],
  ...state.chemicals.map(
    (item) => [
      'chemical',
      item.name,
      item.formula,
      formatQuantity(item.quantity),
      item.unit,
      formatQuantity(item.lowStockThreshold),
      item.notes,
    ],
  ),
  ...state.apparatus.map(
    (item) => [
      'apparatus',
      item.name,
      item.category,
      formatQuantity(item.quantity),
      'pcs',
      formatQuantity(item.lowStockThreshold),
      item.notes,
    ],
  ),
  const <String>[],
  const ['date', 'item', 'action', 'amount', 'note'],
  ...state.logs.map(
    (log) => [
      DateFormat('yyyy-MM-dd').format(log.loggedAt.toLocal()),
      itemNameOf(state, log.itemId),
      log.action.name,
      formatQuantity(log.amount),
      log.note,
    ],
  ),
];

/// A CSV is read by people, so history rows name the item rather than quoting a
/// database id. A deleted item still gets a name, because the log outlives it.
String itemNameOf(InventoryState state, String itemId) {
  for (final item in state.chemicals) {
    if (item.id == itemId) return item.name;
  }
  for (final item in state.apparatus) {
    if (item.id == itemId) return item.name;
  }
  return 'Removed item';
}

String csvCell(String value) {
  final safe = RegExp(r'^[=+\-@]').hasMatch(value) ? "'$value" : value;
  return '"${safe.replaceAll('"', '""')}"';
}

String csvText(List<List<String>> rows) =>
    rows.map((row) => row.map(csvCell).join(',')).join('\n');

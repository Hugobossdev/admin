import 'dart:convert';

import '../../core/order_snapshot.dart';
import '../orders/management/order_vocabulary.dart';

/// Ticket de préparation imprimable (colonne de 80 mm) : ni prix, ni
/// téléphone, ni nom du client, ni adresse précise.
String kitchenTicketHtml({
  required String orderId,
  required List<AdminOrderedItem> items,
  DateTime? orderedAt,
  DateTime? readyAt,
  String zone = '',
  String instructions = '',
}) {
  String e(String value) => htmlEscape.convert(value);
  String line(String css, String text) => '<div class="$css">${e(text)}</div>';
  final rows = StringBuffer();
  for (final item in items) {
    final sub = [
      if (item.variantLabel.isNotEmpty) item.variantLabel,
      ...item.options
          .where((o) => o.label.isNotEmpty)
          .map((o) => o.labelWithCount),
    ].join(' · ');
    rows
      ..write(line('item', '${item.quantity} × ${item.name}'))
      ..write(sub.isEmpty ? '' : line('sub', sub))
      ..writeAll(
        item.removals.map((r) => line('sans', 'SANS ${r.toUpperCase()}')),
      )
      ..write(item.note.isEmpty ? '' : line('sub', 'Note : ${item.note}'))
      ..write(
        item.cakeMessage.isEmpty
            ? ''
            : line('sub', 'Message : ${item.cakeMessage}'),
      )
      ..write(
        item.allergens.isEmpty
            ? ''
            : line('sub', 'Allergènes : ${item.allergens.join(', ')}'),
      );
  }
  final ordered = [
    if (orderedAt != null) 'Commandée ${formatTime(orderedAt)}',
    if (zone.trim().isNotEmpty) zone.trim(),
  ].join(' · ');
  return '''<!doctype html><html lang="fr"><head><meta charset="utf-8">
<title>Ticket ${e(shortOrderId(orderId))}</title>
<style>
@page{size:80mm auto;margin:4mm}
body{font-family:Arial,sans-serif;color:#000;width:72mm;margin:0;font-size:14px}
h1{font-size:26px;margin:0}.ready{font-size:20px;font-weight:bold}
.item{font-size:18px;font-weight:bold;margin-top:8px}.sub{padding-left:14px}
.sans{padding-left:14px;font-size:18px;font-weight:bold}
hr{border:0;border-top:2px dashed #000;margin:8px 0}.notes{font-weight:bold}
</style></head><body>
<h1>${e(shortOrderId(orderId))}</h1>
${readyAt == null ? '' : line('ready', 'Prête pour ${formatTime(readyAt)}')}
${ordered.isEmpty ? '' : line('', ordered)}
<hr>
$rows
${instructions.trim().isEmpty ? '' : '<hr>${line('notes', 'CONSIGNES : ${instructions.trim()}')}'}
</body></html>''';
}

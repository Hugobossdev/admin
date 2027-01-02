import 'dart:convert';

import '../../core/admin_api.dart';
import '../../core/order_snapshot.dart';
import '../orders/management/order_vocabulary.dart';

/// Ticket de préparation imprimable (colonne de 72 mm au plus ; le format du
/// papier vient du pilote d'imprimante) : ni prix, ni téléphone, ni nom du
/// client, ni adresse précise.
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
  if (items.isEmpty) rows.write(line('sub', 'Composition non renseignée'));
  if (items.any((item) => item.memberName.isNotEmpty)) {
    rows.write(line('notes', 'COMMANDE DE GROUPE'));
  }
  for (final (index, item) in items.indexed) {
    if (memberHeading(items, index) case final heading?) {
      rows.write(line('pour', heading));
    }
    // Mêmes lignes que l'écran cuisine (preparation_details.dart), sans prix.
    final subs = [
      if (item.quantity <= 0) 'Quantité non renseignée',
      if (item.variantLabel.isNotEmpty)
        'Variante : ${item.variantLabel}'
      else if (item.variantId.isNotEmpty)
        'Variante : libellé manquant (${item.variantId})',
      for (final o in item.options)
        '${o.heading} : ${o.label.isNotEmpty ? o.labelWithCount : 'libellé manquant (${o.optionId})'}',
    ];
    final after = [
      if (item.options.isEmpty && item.details.isNotEmpty)
        'Composition : ${item.details}',
      if (item.manualDescription.isNotEmpty)
        'Proposition acceptée : ${item.manualDescription}',
      if (item.cakeMessage.isNotEmpty) 'Message : ${item.cakeMessage}',
      if (item.hasReferencePhoto || item.referenceImageUrl.isNotEmpty)
        'Photo de référence jointe : voir le devis gâteau',
      if (item.note.isNotEmpty) 'Note : ${item.note}',
      if (item.allergens.isNotEmpty)
        'Allergènes : ${item.allergens.join(', ')}',
    ];
    rows
      ..write(
        line(
          'item',
          item.quantity > 0 ? '${item.quantity} × ${item.name}' : item.name,
        ),
      )
      ..write(switch (recipeHeading(items, index)) {
        final heading? => line('notes', heading),
        null => '',
      })
      ..writeAll(servingLines(item).map((t) => line('notes', t)))
      ..writeAll(subs.map((t) => line('sub', t)))
      ..writeAll(
        item.removals.map((r) => line('sans', 'SANS ${r.toUpperCase()}')),
      )
      ..writeAll(after.map((t) => line('sub', t)));
  }
  final ordered = [
    if (orderedAt != null) 'Commandée ${formatDateTime(orderedAt)}',
    if (zone.trim().isNotEmpty) zone.trim(),
  ].join(' · ');
  return '''<!doctype html><html lang="fr"><head><meta charset="utf-8">
<title>Ticket ${e(shortOrderId(orderId))}</title>
<style>
@page{margin:4mm}
body{font-family:Arial,sans-serif;color:#000;max-width:72mm;margin:0;font-size:14px}
h1{font-size:26px;margin:0}.ready{font-size:20px;font-weight:bold}
.item{font-size:18px;font-weight:bold;margin-top:8px}.sub{padding-left:14px}
.pour{font-size:20px;font-weight:bold;margin-top:12px;border-bottom:1px solid #000}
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

String kdsKitchenTicketHtml(AdminKdsTicket t) => kitchenTicketHtml(
  orderId: t.orderId,
  items: t.orderedItems,
  // createdAt du ticket est sa mise en production, pas l'heure de commande.
  readyAt: t.expectedReadyAt ?? t.estimatedReadyAt,
  instructions: t.instructions,
);

String orderKitchenTicketHtml(AdminOrderDetail d) => kitchenTicketHtml(
  orderId: d.order.id,
  items: d.order.orderedItems,
  orderedAt: d.order.createdAt,
  // Le détail d'une commande ne porte l'estimation que dans son ticket.
  readyAt: DateTime.tryParse('${d.ticket?['estimatedReadyAt'] ?? ''}'),
  zone: d.order.address['district'] is String
      ? d.order.address['district'] as String
      : '',
  instructions: d.order.instructions,
);

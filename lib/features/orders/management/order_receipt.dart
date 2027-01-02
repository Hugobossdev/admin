import '../../../core/admin_api.dart';
import '../../../core/money.dart';
import 'order_vocabulary.dart';

String _escape(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

/// Reçu de commande imprimable, construit uniquement à partir des données
/// serveur (snapshot des articles et montants figés). Ce n'est pas une facture
/// fiscale : les mentions légales d'une facture ne sont pas encore définies.
String orderReceiptHtml(AdminOrderDetail detail, {DateTime? printedAt}) {
  final order = detail.order;
  final address = order.address;
  final addressLine = [
    address['line1'],
    address['district'],
    address['city'],
  ].whereType<String>().where((v) => v.trim().isNotEmpty).join(', ');
  final rows = StringBuffer();
  for (final item in order.orderedItems) {
    final options = item.options
        .where((o) => o.label.isNotEmpty)
        .map((o) => o.labelWithPrice(formatXof, quantity: item.quantity));
    final extra = [
      if (item.variantLabel.isNotEmpty) item.variantLabel,
      ...options,
      if (item.note.isNotEmpty) 'Note : ${item.note}',
    ].join(' · ');
    rows.write(
      '<tr><td>${item.quantity} × ${_escape(item.name)}'
      '${extra.isEmpty ? '' : '<div class="sub">${_escape(extra)}</div>'}'
      '${item.removals.map((r) => '<div class="sans">${_escape('SANS ${r.toUpperCase()}')}</div>').join()}</td>'
      '<td class="num">${item.unitPrice == null ? '—' : _escape(formatXof(item.unitPrice!))}</td>'
      '<td class="num">${item.lineTotal == null ? '—' : _escape(formatXof(item.lineTotal!))}</td></tr>',
    );
  }
  String line(String label, int amount, {bool strong = false}) =>
      '<tr class="${strong ? 'total' : ''}"><td colspan="2">${_escape(label)}</td>'
      '<td class="num">${_escape(formatXof(amount))}</td></tr>';
  final paid = detail.payments
      .where(
        (p) => [
          'SUCCEEDED',
          'PARTIALLY_REFUNDED',
          'REFUNDED',
        ].contains(p['status']),
      )
      .fold<int>(
        0,
        (sum, p) => sum + (p['amount'] is int ? p['amount'] as int : 0),
      );
  final references = detail.payments
      .map((p) => p['providerReference'])
      .whereType<String>()
      .where((r) => !isTechnicalPaymentReference(r))
      .toSet()
      .join(', ');
  final status = operationalStyle(order.operationalStatus).label;
  return '''<!doctype html><html lang="fr"><head><meta charset="utf-8">
<title>Reçu ${_escape(shortOrderId(order.id))}</title>
<style>
body{font-family:Manrope,Arial,sans-serif;color:#24211F;margin:24px;font-size:13px}
h1{font-size:18px;margin:0 0 4px}.muted{color:#705D55}.sub{color:#705D55;font-size:11px}.sans{color:#C23A45;font-weight:800;font-size:14px}
table{width:100%;border-collapse:collapse;margin-top:14px}td,th{padding:6px 4px;border-bottom:1px solid #E4E7EC;text-align:left;vertical-align:top}
.num{text-align:right;white-space:nowrap}.total td{font-weight:800;border-top:2px solid #24211F}
.box{margin-top:12px}footer{margin-top:20px;font-size:11px;color:#705D55}
</style></head><body>
<h1>Miadounou Express — Reçu de commande</h1>
<div class="muted">Commande ${_escape(order.id)}</div>
<div class="box">Passée le ${_escape(formatDateTime(order.createdAt))} · Statut : ${_escape(status)}</div>
<div class="box"><strong>Client :</strong> ${_escape(order.customer)}${detail.customerPhone.isEmpty ? '' : ' · ${_escape(detail.customerPhone)}'}<br>
<strong>Livraison :</strong> ${_escape(addressLine.isEmpty ? order.zone : addressLine)}</div>
${order.instructions.isEmpty ? '' : '<div class="box"><strong>Instructions :</strong> ${_escape(order.instructions)}</div>'}
<table><thead><tr><th>Article</th><th class="num">Prix unitaire</th><th class="num">Montant</th></tr></thead><tbody>
$rows
${line('Sous-total', detail.subtotal)}
${detail.discount > 0 ? line('Remise', -detail.discount) : ''}
${detail.coveredAmount > 0 ? line('Couvert par l’abonnement', -detail.coveredAmount) : ''}
${line('Frais de livraison', detail.deliveryFee)}
${detail.serviceFee > 0 ? line('Frais de service', detail.serviceFee) : ''}
${line('Total', order.total, strong: true)}
</tbody></table>
<div class="box"><strong>Paiement :</strong> ${_escape(paymentMethodLabel(detail.paymentMethod, channel: order.paymentChannel, sandbox: order.isSandbox))} — ${_escape(paymentStatusLabel(order.paymentStatus, method: detail.paymentMethod))}<br>
<strong>Montant encaissé :</strong> ${_escape(formatXof(paid))}${references.isEmpty ? '' : '<br><strong>Référence(s) :</strong> ${_escape(references)}'}</div>
<footer>Montants en francs CFA (XOF). Document imprimé le ${_escape(formatDateTime(printedAt ?? DateTime.now()))} — reçu de commande, ne vaut pas facture.</footer>
</body></html>''';
}

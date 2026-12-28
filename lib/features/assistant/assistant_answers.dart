import '../../core/admin_api.dart';
import '../../core/money.dart';
import '../dashboard/attention_items.dart';
import '../orders/management/order_vocabulary.dart';

/// Question prête de l'assistant : la réponse ne contient que des chiffres du
/// tableau de bord servi par le Core API, jamais de texte inventé.
class AssistantQuestion {
  const AssistantQuestion(this.title, this.page, this.pageLabel, this.answer);
  final String title, pageLabel;

  /// Écran où agir (numéros de `adminPaths`).
  final int page;
  final List<String> Function(AdminDashboardSnapshot) answer;
}

/// Période demandée au tableau de bord (son défaut serait la seule journée).
const assistantRange = '7d';

const _noOrders = ['Aucune commande sur les 7 derniers jours.'];

List<String> _attention(AdminDashboardSnapshot d) {
  final lines = [
    for (final e in attentionEntries(d)) '${e.title} : ${e.detail}',
  ];
  return lines.isEmpty ? const ['Rien à traiter pour le moment.'] : lines;
}

List<String> _sales(AdminDashboardSnapshot d) {
  if (d.orders <= 0) return _noOrders;
  final best = d.daily.fold<AdminDashboardDay?>(
    null,
    (top, day) => day.orders > (top?.orders ?? 0) ? day : top,
  );
  final date = DateTime.tryParse(best?.date ?? '');
  String two(int n) => n.toString().padLeft(2, '0');
  return [
    'Sur les 7 derniers jours : ${d.orders} commande(s)'
        '${d.paidOrders == null ? '' : ', dont ${d.paidOrders} payée(s)'}.',
    'Valeur des commandes payées, avant remboursements : ${formatXof(d.grossRevenue)}.',
    'Panier moyen : ${formatXof(d.averageBasket)}.',
    if (best != null && date != null)
      'Meilleur jour : ${two(date.day)}/${two(date.month)} (${best.orders} commandes).',
  ];
}

List<String> _orders(AdminDashboardSnapshot d) {
  final lines = [
    for (final step in d.ordersByOperationalStatus.entries)
      if (step.value > 0) '${operationalStyle(step.key).label} : ${step.value}',
  ];
  return lines.isEmpty
      ? _noOrders
      : ['Commandes passées sur les 7 derniers jours :', ...lines];
}

List<String> _stock(AdminDashboardSnapshot d) {
  // Le stock des produits vendus arrive par les alertes du catalogue.
  final products = [
    for (final alert in d.catalog?.alerts ?? const <AdminDashboardAlert>[])
      if (alert.code.startsWith('STOCK_') && alert.count > 0)
        'Produits : ${alert.label}',
  ];
  return [
    d.lowStock > 0
        ? '${d.lowStock} ingrédient(s) à réapprovisionner.'
        : 'Aucun ingrédient à réapprovisionner.',
    if (products.isEmpty)
      'Aucune alerte de stock sur les produits.'
    else
      ...products,
  ];
}

const assistantQuestions = [
  AssistantQuestion(
    'Que dois-je traiter maintenant ?',
    0,
    'Ouvrir le tableau de bord',
    _attention,
  ),
  AssistantQuestion(
    'Comment vont les ventes ?',
    13,
    'Ouvrir les rapports',
    _sales,
  ),
  AssistantQuestion(
    'Où en sont les commandes ?',
    1,
    'Ouvrir les commandes',
    _orders,
  ),
  AssistantQuestion('Comment va le stock ?', 5, 'Ouvrir le stock', _stock),
];

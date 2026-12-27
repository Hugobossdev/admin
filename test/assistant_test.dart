import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/assistant/assistant_answers.dart';
import 'package:miadounou_admin/features/orders/management/order_vocabulary.dart';

final _busy = AdminDashboardSnapshot.fromJson({
  'period': {
    'from': '2026-12-21T00:00:00.000Z',
    'to': '2026-12-27T23:59:59.000Z',
    'timeZone': 'Africa/Porto-Novo',
    'label': '7 derniers jours',
  },
  'orders': 142,
  'paidOrders': 131,
  'paidOrderValue': 486500,
  'averageBasket': 3710,
  'pendingProduction': 4,
  'lowStock': 3,
  'ordersByOperationalStatus': {
    'preparing': 4,
    'in_delivery': 2,
    'delivered': 0,
  },
  'daily': [
    {'date': '2026-12-25', 'orders': 12, 'paidOrders': 11},
    {'date': '2026-12-26', 'orders': 31, 'paidOrders': 30},
    {'date': '2026-12-27', 'orders': 9, 'paidOrders': 9},
  ],
});
final _empty = AdminDashboardSnapshot.fromJson(const <String, dynamic>{});

List<String> _answer(String title, AdminDashboardSnapshot d) =>
    assistantQuestions.singleWhere((q) => q.title == title).answer(d);

void main() {
  test('les quatre questions, dans l’ordre, visent chacune un écran', () {
    expect(
      [for (final q in assistantQuestions) '${q.title} → ${q.page}'],
      [
        'Que dois-je traiter maintenant ? → 0',
        'Comment vont les ventes ? → 13',
        'Où en sont les commandes ? → 1',
        'Comment va le stock ? → 5',
      ],
    );
  });

  test('à traiter : les entrées d’attention du tableau de bord', () {
    expect(_answer('Que dois-je traiter maintenant ?', _busy), [
      'Stock faible : 3 ingrédient(s) à réapprovisionner',
      'Production : 4 ticket(s) en cours',
    ]);
    expect(_answer('Que dois-je traiter maintenant ?', _empty), [
      'Rien à traiter pour le moment.',
    ]);
  });

  test('ventes : les chiffres du serveur et le meilleur jour', () {
    expect(_answer('Comment vont les ventes ?', _busy), [
      '7 derniers jours : 142 commande(s), dont 131 payée(s).',
      'Montant encaissé : 486 500 F.',
      'Panier moyen : 3 710 F.',
      'Meilleur jour : 26/12 (31 commandes).',
    ]);
    expect(_answer('Comment vont les ventes ?', _empty), [
      'Aucune commande sur la période.',
    ]);
  });

  test('commandes : une ligne par étape non vide', () {
    expect(_answer('Où en sont les commandes ?', _busy), [
      '${operationalStyle('preparing').label} : 4',
      '${operationalStyle('in_delivery').label} : 2',
    ]);
    expect(_answer('Où en sont les commandes ?', _empty), [
      'Aucune commande sur la période.',
    ]);
  });

  test('stock : le nombre d’ingrédients sous leur seuil', () {
    expect(_answer('Comment va le stock ?', _busy), [
      '3 ingrédient(s) sous leur seuil.',
    ]);
    expect(_answer('Comment va le stock ?', _empty), [
      'Aucun ingrédient sous son seuil.',
    ]);
  });
}

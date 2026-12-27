import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/order_snapshot.dart';
import 'package:miadounou_admin/features/production/kitchen_ticket.dart';

List<AdminOrderedItem> _items({String note = 'bien cuit'}) => orderedSnapshot([
  {
    'productName': 'Poulet braisé',
    'quantity': 2,
    'unitPrice': 1500,
    'lineTotal': 3600,
    'variantLabel': 'Grande',
    'note': note,
    'modifiers': [
      {
        'groupId': 'extra',
        'groupTitle': 'Supplément',
        'optionId': 'fromage',
        'optionLabel': 'Fromage',
        'priceDelta': 300,
        'quantity': 2,
      },
    ],
    'removals': [
      {'id': 'tomate', 'label': 'Tomate'},
    ],
    'allergens': ['Arachides'],
    'cake': {'message': 'Joyeux anniversaire'},
  },
]);

void main() {
  test('le ticket porte tout ce que la cuisine doit lire', () {
    final html = kitchenTicketHtml(
      orderId: 'a1b2c3d4-0000-0000-0000-000000000000',
      items: _items(),
      orderedAt: DateTime(2026, 12, 27, 12, 5),
      readyAt: DateTime(2026, 12, 27, 12, 40),
      zone: 'Cadjehoun',
      instructions: 'Sonner deux fois',
    );
    for (final expected in [
      '#A1B2C3D4',
      'Prête pour 12:40',
      'Commandée 12:05 · Cadjehoun',
      '2 × Poulet braisé',
      'Grande',
      '2× Fromage',
      'SANS TOMATE',
      'Note : bien cuit',
      'Message : Joyeux anniversaire',
      'Allergènes : Arachides',
      'CONSIGNES : Sonner deux fois',
      '80mm',
    ]) {
      expect(html, contains(expected));
    }
  });

  test('le ticket ne montre aucun prix', () {
    final html = kitchenTicketHtml(orderId: 'commande', items: _items());
    expect(html, isNot(contains('CFA')));
    expect(html, isNot(contains('300')));
    expect(html, isNot(contains('1500')));
    expect(html, isNot(contains('3600')));
  });

  test('un texte venu du serveur sort échappé', () {
    final html = kitchenTicketHtml(
      orderId: '<i>x',
      items: _items(note: '<b>cuit</b>'),
      zone: '<u>z',
      instructions: '<script>alert(1)</script>',
    );
    expect(html, contains('&lt;b&gt;cuit&lt;'));
    expect(html, isNot(contains('<b>')));
    expect(html, contains('&lt;script&gt;'));
    expect(html, isNot(contains('<script>')));
    expect(html, isNot(contains('<i>x')));
    expect(html, isNot(contains('<u>z')));
  });

  test('sans heure, quartier ni consignes, les lignes disparaissent', () {
    final html = kitchenTicketHtml(orderId: 'commande', items: const []);
    expect(html, contains('#commande'));
    expect(html, isNot(contains('Prête pour')));
    expect(html, isNot(contains('Commandée')));
    expect(html, isNot(contains('CONSIGNES')));
    expect(html, isNot(contains('null')));
    expect(html, isNot(contains('—')));
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/order_snapshot.dart';
import 'package:miadounou_admin/features/orders/management/order_detail_view.dart';
import 'package:miadounou_admin/features/production/kitchen_ticket.dart';
import 'package:miadounou_admin/features/production/ticket_detail.dart';

import 'kds_detail_test.dart' as kds;
import 'order_management_test.dart' as orders;

const _webOnly = 'Impression disponible uniquement dans le navigateur.';

Future<void> _printFrom(WidgetTester tester, Widget view) async {
  tester.view.physicalSize = const Size(1440, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: view)));
  await tester.pumpAndSettle();
  final button = find.text('Imprimer le ticket');
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
  // Hors navigateur, l'impression est refusée avec un message clair.
  expect(find.text(_webOnly), findsOneWidget);
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox.shrink());
}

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

  testWidgets('la fiche du ticket cuisine propose « Imprimer le ticket »', (
    tester,
  ) async {
    final api = kds.client((_) async => kds.ok(kds.fixture(1, 'ACTIVE')));
    await _printFrom(tester, KdsTicketDetail(api: api, ticketId: 'ticket'));
  });

  testWidgets('la fiche de la commande propose « Imprimer le ticket »', (
    tester,
  ) async {
    final api = orders.apiFor(
      (request) async => orders.ok(
        request.url.path.endsWith(orders.orderId)
            ? orders.orderJson()
            : {'items': []},
      ),
    );
    await _printFrom(
      tester,
      SingleChildScrollView(
        child: OrderDetailView(api: api, orderId: orders.orderId),
      ),
    );
  });
}

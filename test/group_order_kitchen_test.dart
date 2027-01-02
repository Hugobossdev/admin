import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/order_snapshot.dart';
import 'package:miadounou_admin/features/orders/preparation_details.dart';
import 'package:miadounou_admin/features/production/kitchen_ticket.dart';
import 'package:miadounou_admin/features/production/ticket_detail.dart';

import 'kds_detail_test.dart' as kds;

/// Deux plats pour Koffi puis un pour Awa, comme le serveur les range.
List<Map<String, dynamic>> _dishes({
  String? koffi = 'Koffi',
  String? awa = 'Awa',
}) => [
  for (final (name, member) in [
    ('Garba royal', koffi),
    ('Bissap', koffi),
    ('Alloco poisson', awa),
  ])
    {
      'productName': name,
      'quantity': 1,
      'allergens': <String>[],
      'memberName': ?member,
    },
];

Future<void> _show(WidgetTester tester, Widget view) async {
  tester.view.physicalSize = const Size(1440, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: view)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'fiche et écran cuisine : commande de groupe, plats par personne',
    (tester) async {
      await _show(
        tester,
        PreparationDetails(items: orderedSnapshot(_dishes()), instructions: ''),
      );
      expect(find.text('Commande de groupe'), findsOneWidget);
      expect(find.text('Pour Koffi'), findsOneWidget);
      expect(find.text('Pour Awa'), findsOneWidget);
      double top(String text) => tester.getTopLeft(find.text(text)).dy;
      expect(top('1 × Bissap'), lessThan(top('Pour Awa')));
      expect(top('Pour Awa'), lessThan(top('1 × Alloco poisson')));
    },
  );

  testWidgets('ticket ouvert, plat par plat : chaque prénom une fois', (
    tester,
  ) async {
    final base = kds.fixture(1, 'ACTIVE');
    final ticket = {
      ...base,
      'order': {'items': _dishes(), 'instructions': ''},
      'preparation': {
        'lines': [
          for (var index = 0; index < 3; index++)
            {'index': index, 'station': '', 'state': 'ACTIVE', 'reason': ''},
        ],
        'quality': null,
        'packaging': null,
      },
    };
    await _show(
      tester,
      KdsTicketDetail(
        api: kds.client((_) async => kds.ok(ticket)),
        ticketId: 'ticket',
      ),
    );
    expect(find.text('Commande de groupe'), findsOneWidget);
    expect(find.text('Pour Koffi'), findsOneWidget);
    expect(find.text('Pour Awa'), findsOneWidget);
    expect(find.text('1 × Bissap'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('ticket imprimé : prénoms en tête de leurs plats, et échappés', () {
    final html = kitchenTicketHtml(
      orderId: 'commande',
      items: orderedSnapshot(_dishes(awa: '<b>Awa</b>')),
    );
    expect(html, contains('COMMANDE DE GROUPE'));
    expect('Pour Koffi'.allMatches(html), hasLength(1));
    expect(html, contains('Pour &lt;b&gt;Awa'));
    expect(html, isNot(contains('<b>Awa')));
    expect(html.indexOf('Bissap'), lessThan(html.indexOf('Pour &lt;b')));
    expect(html.indexOf('Pour &lt;b'), lessThan(html.indexOf('Alloco')));
  });

  testWidgets('commande ordinaire : rien de plus qu’avant', (tester) async {
    final items = orderedSnapshot(_dishes(koffi: null, awa: null));
    await _show(tester, PreparationDetails(items: items, instructions: ''));
    expect(find.text('Commande de groupe'), findsNothing);
    expect(find.textContaining('Pour '), findsNothing);
    final html = kitchenTicketHtml(orderId: 'commande', items: items);
    expect(html, isNot(contains('GROUPE')));
    expect(html, isNot(contains('Pour ')));
  });
}

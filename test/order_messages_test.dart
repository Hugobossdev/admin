import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:miadounou_admin/features/orders/management/order_detail_view.dart';

import 'order_management_test.dart' as orders;

const _conversation = {
  'open': false,
  'messages': [
    {
      'id': 'm1',
      'fromCustomer': true,
      'driverId': 'kodjo',
      'driverName': 'Kodjo M.',
      'body': 'Je suis au portail bleu',
      'createdAt': '2026-12-27T12:01:00.000Z',
    },
    {
      'id': 'm2',
      'fromCustomer': false,
      'driverId': 'kodjo',
      'driverName': 'Kodjo M.',
      'body': 'J’arrive',
      'createdAt': '2026-12-27T12:02:00.000Z',
    },
    {
      'id': 'm3',
      'fromCustomer': false,
      'driverId': 'afi',
      'driverName': 'Afi',
      'body': 'Je reprends la course',
      'createdAt': '2026-12-27T12:09:00.000Z',
    },
  ],
};

/// Ouvre la fiche ; renvoie le nombre de lectures de la conversation.
Future<int Function()> _open(
  WidgetTester tester, {
  bool allowed = true,
  http.Response Function()? messages,
}) async {
  tester.view.physicalSize = const Size(1440, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  var reads = 0;
  final api = orders.apiFor((request) async {
    final path = request.url.path;
    if (path.endsWith('/messages')) {
      reads++;
      return (messages ?? () => orders.ok(_conversation))();
    }
    return orders.ok(
      path.endsWith(orders.orderId) ? orders.orderJson() : {'items': []},
    );
  });
  if (allowed) api.permissions = {...?api.permissions, 'orders.incidents'};
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: OrderDetailView(api: api, orderId: orders.orderId),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return () => reads;
}

Future<void> _read(WidgetTester tester) async {
  final button = find.text('Voir la conversation');
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('sans le droit incidents, la conversation n’est pas proposée', (
    tester,
  ) async {
    final reads = await _open(tester, allowed: false);
    expect(find.text('Conversation client-livreur'), findsNothing);
    expect(find.text('Voir la conversation'), findsNothing);
    expect(reads(), 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'la conversation n’est lue que sur demande, un échange par livreur',
    (tester) async {
      final reads = await _open(tester);
      expect(find.text('Conversation client-livreur'), findsOneWidget);
      expect(reads(), 0);
      await _read(tester);
      expect(reads(), 1);
      expect(find.text('Échange avec Kodjo M.'), findsOneWidget);
      expect(find.text('Échange avec Afi'), findsOneWidget);
      expect(find.text('Je suis au portail bleu'), findsOneWidget);
      expect(find.text('J’arrive'), findsOneWidget);
      expect(find.text('Je reprends la course'), findsOneWidget);
      expect(find.textContaining('Client · '), findsOneWidget);
      expect(find.textContaining('Kodjo M. · '), findsOneWidget);
      expect(find.text('Messagerie fermée.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('sans message, l’écran rappelle la conservation de 30 jours', (
    tester,
  ) async {
    await _open(
      tester,
      messages: () => orders.ok({'open': true, 'messages': []}),
    );
    await _read(tester);
    expect(
      find.text('Aucun message. Les messages sont effacés après 30 jours.'),
      findsOneWidget,
    );
    expect(find.text('Messagerie ouverte.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('un refus du serveur s’affiche et laisse réessayer', (
    tester,
  ) async {
    await _open(tester, messages: () => http.Response('{}', 403));
    await _read(tester);
    expect(find.textContaining('Lecture impossible'), findsOneWidget);
    expect(find.text('Voir la conversation'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

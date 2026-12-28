import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/features/orders/cake_quotes_panel.dart';
import 'package:miadounou_admin/features/crm/privacy_preparation.dart';
import 'package:miadounou_admin/features/shell/operation_form.dart';

import 'catalog_editor_test.dart' as f;
import 'kitchens_l07_test.dart' as h;

Map<String, dynamic> cakeFixture() => {
  'id': f.p,
  'kitchenId': f.a,
  'productId': f.c,
  'status': 'OFFERED',
  'version': 2,
  'unitPriceMinor': 4200,
  'description': 'Gâteau vanille, décoration selon la référence validée',
  'requestedAt': '2027-01-12T14:00:00Z',
  'expiresAt': '2027-01-10T14:00:00Z',
  'request': {
    'requestedTime': '2027-01-12T14:00:00Z',
    'summary': {
      'productName': 'Gâteau vanille',
      'options': ['Fleurs en sucre'],
    },
    'item': {'note': 'Sans inscription', 'cake': null},
  },
  'quote': {
    'totals': {'total': 4700, 'deliveryFee': 500},
  },
};
Map<String, dynamic> privacyFixture() => {
  'verified': true,
  'fingerprint': 'f' * 64,
  'policy': null,
  'deletionScheduledAt': '2027-01-17T10:00:00.000Z',
  'anonymizedAt': null,
  'effectiveDeletion': false,
  'executionAvailable': true,
  'inventory': {
    for (final k in [
      'addresses',
      'orders',
      'tickets',
      'notes',
      'devices',
      'quotes',
      'files',
      'consents',
      'notifications',
      'openOrders',
      'openRefunds',
      'openCakes',
      'subscriptions',
      'groups',
    ])
      k: 2,
  },
  'categories': [
    {'key': 'profile', 'label': 'Profil et coordonnées'},
    {'key': 'commerce', 'label': 'Commandes et preuves financières'},
  ],
  'retainedNotice': 'Aucune donnée n’est effacée par cette préparation.',
};
void main() {
  test('French Cake dates reject calendar normalization and preserve UTC', () {
    expect(
      parseFrenchOperationDate('29/02/2028 14:05'),
      DateTime.utc(2028, 2, 29, 14, 5),
    );
    for (final value in [
      '31/11/2027 14:00',
      '29/02/2027 14:00',
      '12/01/2027 24:00',
      '12/01/2027 14:60',
      '2027-01-12T14:00:00Z',
    ]) {
      expect(parseFrenchOperationDate(value), isNull, reason: value);
    }
    expect(
      frenchOperationDate('2027-01-12T15:00:00+01:00'),
      '12/01/2027 14:00',
    );
  });
  testWidgets('Cake offer validates French input and sends a UTC instant', (
    tester,
  ) async {
    final writes = <Map<String, dynamic>>[];
    final api = f.apiFor((r) async {
      if (r.method == 'POST') {
        writes.add(jsonDecode(r.body) as Map<String, dynamic>);
      }
      return f.ok(cakeFixture());
    })..permissions = {'cake.read', 'cake.write'};
    await h.host(tester, (_) => CakeQuoteDetail(api: api, id: f.p));
    await f.press(tester, 'Proposer un prix');
    expect(find.text('12/01/2027 14:00'), findsOneWidget);
    await f.enter(tester, 'Motif (3 à 500 caractères)', 'Validation cuisine');
    await f.enter(tester, 'Livraison prévue (UTC)', '31/11/2027 14:00');
    await f.press(tester, 'Confirmer');
    expect(writes, isEmpty);
    expect(
      find.textContaining('Date et heure valides requises'),
      findsOneWidget,
    );
    await f.enter(tester, 'Livraison prévue (UTC)', '20/11/2027 14:30');
    await f.press(tester, 'Confirmer');
    expect(writes.single['requestedTime'], '2027-11-20T14:30:00.000Z');
    expect(writes.single['unitPriceMinor'], 4200);
    expect(writes.single['version'], 2);
  });
  testWidgets(
    'Cake dossier shows complete price and hides write actions for read only roles',
    (tester) async {
      final api = f.apiFor((_) async => f.ok(cakeFixture()))
        ..permissions = {'cake.read'};
      await h.host(tester, (_) => CakeQuoteDetail(api: api, id: f.p));
      expect(find.text('Total à payer : 4700 XOF'), findsOneWidget);
      expect(find.text('Proposer un prix'), findsNothing);
      expect(find.text('Options : Fleurs en sucre'), findsOneWidget);
      final semantics = tester.ensureSemantics();
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('Cake late detail does not appear after kitchen change', (
    tester,
  ) async {
    final pending = Completer<dynamic>();
    final api = f.apiFor((_) async => f.ok(await pending.future))
      ..permissions = {'cake.read', 'cake.write'};
    await tester.pumpWidget(
      MaterialApp(
        home: CakeQuoteDetail(api: api, id: f.p),
      ),
    );
    await tester.pump();
    api.kitchenScope.select(f.b);
    await tester.pump();
    pending.complete(cakeFixture());
    await tester.pumpAndSettle();
    expect(find.text('Total à payer : 4700 XOF'), findsNothing);
    expect(find.text('Proposer un prix'), findsNothing);
    expect(find.textContaining('Contexte modifié'), findsOneWidget);
  });
  testWidgets(
    'a Cake link cannot expose actions in a mismatched kitchen context',
    (tester) async {
      final api = f.apiFor(
        (_) async => f.ok({...cakeFixture(), 'kitchenId': f.b}),
      )..permissions = {'cake.read', 'cake.write'};
      await h.host(tester, (_) => CakeQuoteDetail(api: api, id: f.p));
      expect(find.text('Total à payer : 4700 XOF'), findsNothing);
      expect(find.text('Proposer un prix'), findsNothing);
      expect(find.textContaining('autre cuisine'), findsOneWidget);
    },
  );
  testWidgets(
    'privacy preparation shows the scheduled anonymization and has no erasure action',
    (tester) async {
      final api = f.apiFor((_) async => f.ok(privacyFixture()))
        ..permissions = {'privacy.prepare'};
      await h.host(
        tester,
        (_) => PrivacyPreparationDialog(api: api, ticketId: f.p),
      );
      expect(find.text('Exécution bloquée'), findsNothing);
      expect(
        find.text('Anonymisation automatique prévue le 17/01/2027.'),
        findsOneWidget,
      );
      expect(find.text('Enregistrer la préparation'), findsOneWidget);
      expect(find.text('Supprimer le compte'), findsNothing);
      api.kitchenScope.select(f.b);
      await tester.pumpAndSettle();
      expect(find.text('Enregistrer la préparation'), findsNothing);
    },
  );
  test('account deletion label follows the real state', () {
    expect(
      accountDeletionLabel({'anonymizedAt': '2027-01-17T12:00:00.000Z'}),
      'Compte anonymisé le 17/01/2027. Commandes, paiements et écritures conservés.',
    );
    expect(
      accountDeletionLabel({'deletionScheduledAt': '2027-01-17T10:00:00.000Z'}),
      'Anonymisation automatique prévue le 17/01/2027.',
    );
    expect(
      accountDeletionLabel({'stage': 'RECEIVED'}),
      'Aucune anonymisation planifiée pour ce compte.',
    );
  });
}

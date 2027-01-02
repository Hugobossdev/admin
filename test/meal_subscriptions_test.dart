import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/crm/customer_detail.dart';
import 'package:miadounou_admin/features/orders/management/order_detail_view.dart';
import 'package:miadounou_admin/features/orders/management/order_receipt.dart';
import 'package:miadounou_admin/features/reports/reports_page.dart';
import 'package:miadounou_admin/features/shell/operation_actions.dart';
import 'package:miadounou_admin/features/shell/operation_form.dart';
import 'package:miadounou_admin/features/shell/operations_page.dart';

import 'catalog_editor_test.dart' as f;
import 'order_management_test.dart' as o;
import 'reports_l10_test.dart' show reportFixture;
import 'support/mutation_backend.dart';

const dishes = 'aaaaaaaa-1111-4111-8111-111111111111';
const zone = 'bbbbbbbb-1111-4111-8111-111111111111';
const period = 'cccccccc-1111-4111-8111-111111111111';

Map<String, dynamic> plan({String status = 'DRAFT'}) => {
  'id': f.p,
  'name': 'Midi',
  'description': 'Cinq repas',
  'price': 9000,
  'days': 7,
  'meals': 5,
  'cap': 4000,
  'categoryIds': [dishes],
  'deliveryIncluded': true,
  'deliveryDays': [1, 3],
  'zoneIds': <String>[],
  'status': status,
  'version': 4,
};

http.Response choices(http.Request r) => f.ok({
  'items': r.url.queryParameters['kind'] == 'zones'
      ? [
          {'id': zone, 'name': 'Cocody · Cuisine centrale'},
        ]
      : [
          {'id': dishes, 'name': 'Plats'},
        ],
  'hasMore': false,
});

void large(WidgetTester t) {
  t.view.physicalSize = const Size(1440, 2400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

Future<List<http.Request>> planForm(
  WidgetTester t, {
  Map<String, dynamic>? record,
  http.Response Function(http.Request)? answer,
}) async {
  large(t);
  final writes = <http.Request>[];
  final api = f.apiFor((r) async {
    if (r.method == 'GET') return choices(r);
    writes.add(r);
    return answer?.call(r) ?? f.ok({'id': f.p, 'version': 5});
  })..permissions = {'marketing.read', 'marketing.write'};
  await f.host(
    t,
    () => OperationDialog(
      api: api,
      action: operationsFor(
        '/admin/subscription-plans',
        record,
        'ADMIN',
      ).single,
      record: record ?? const {},
    ),
  );
  return writes;
}

Map<String, dynamic> subscription({String status = 'ACTIVE'}) => {
  'id': f.r,
  'status': status,
  'cancelAtEnd': false,
  'current': {
    'terms': {'name': 'Midi'},
    'startsAt': '2027-01-04T10:00:00.000Z',
    'endsAt': '2027-01-12T00:00:00.000Z',
  },
  'last': {
    'terms': {'name': 'Midi'},
    'startsAt': '2027-01-04T10:00:00.000Z',
    'endsAt': '2027-01-12T00:00:00.000Z',
  },
  'meals': {
    'available': 3,
    'carried': 1,
    'reserved': 1,
    'consumed': 2,
    'returned': 0,
  },
  'grace': <dynamic>[],
  'periods': [
    {
      'id': period,
      'name': 'Midi',
      'price': 9000,
      'status': 'PAID',
      'paidAt': '2027-01-04T10:00:00.000Z',
      'startsAt': '2027-01-04T10:00:00.000Z',
      'endsAt': '2027-01-12T00:00:00.000Z',
      'refunded': 0,
      'refundable': 9000,
    },
  ],
};

Map<String, dynamic> customer() => {
  'id': f.c,
  'displayName': 'Client synthétique',
  'active': true,
  'createdAt': '2026-12-01T10:00:00.000Z',
  'customerTags': <String>[],
  'customerVersion': 1,
  'resources': <String>[],
};

Map<String, dynamic> coveredOrder({
  String production = 'READY',
  bool returnByDefault = true,
}) => {
  ...o.orderJson(operational: 'ready'),
  'productionStatus': production,
  'coveredAmount': 3000,
  'automatic': true,
  'total': 500,
  'includedMeals': {
    'quantity': 2,
    'returned': 0,
    'canKeep': production != 'NOT_STARTED',
    'returnByDefault': returnByDefault,
  },
};

Future<List<dynamic>> orderSheet(
  WidgetTester t,
  Map<String, dynamic> order,
) async {
  large(t);
  final bodies = <dynamic>[];
  final backend = MutationBackend((r) async {
    bodies.add(jsonDecode(r.body));
    return o.ok({'id': o.orderId, 'status': 'CANCELED'});
  });
  final api = o.apiFor(
    (r) async => r.url.path.contains('/mutation-intents')
        ? backend.call(r)
        : o.ok(order),
  );
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: OrderDetailView(api: api, orderId: o.orderId),
      ),
    ),
  );
  await t.pumpAndSettle();
  return bodies;
}

Future<void> openCancel(WidgetTester t, String reason) async {
  await f.press(t, 'Annuler la commande');
  await t.tap(find.byType(DropdownButtonFormField<String>).last);
  await t.pumpAndSettle();
  await t.tap(find.text(reason).last);
  await t.pumpAndSettle();
}

final mealsBox = find.widgetWithText(
  CheckboxListTile,
  'Rendre les 2 repas inclus',
);
Future<void> confirmCancel(WidgetTester t) async {
  await t.tap(find.widgetWithText(FilledButton, 'Annuler la commande').last);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('créer une formule : tous les choix partent au bon format', (
    t,
  ) async {
    final sent = await planForm(t);
    expect(find.text('Jus'), findsNothing);
    for (final entry in {
      'Nom': 'Midi',
      'Prix en XOF': '9000',
      'Nombre de repas': '5',
      'Prix de plat couvert par repas, en XOF': '4000',
      'Motif (3 à 500 caractères)': 'Offre du midi',
    }.entries) {
      await f.enter(t, entry.key, entry.value);
    }
    await t.tap(find.byType(DropdownButtonFormField<String>).first);
    await t.pumpAndSettle();
    await t.tap(find.text('7 jours').last);
    await t.pumpAndSettle();
    await t.tap(find.byType(DropdownButtonFormField<String>).last);
    await t.pumpAndSettle();
    await t.tap(find.text('Publiée').last);
    await t.pumpAndSettle();
    for (final chip in ['Plats', 'lundi', 'mercredi']) {
      await t.tap(find.widgetWithText(FilterChip, chip));
      await t.pump();
    }
    await f.press(t, 'Confirmer');
    expect(sent.single.method, 'POST');
    expect(jsonDecode(sent.single.body), {
      'name': 'Midi',
      'description': '',
      'price': 9000,
      'days': 7,
      'meals': 5,
      'cap': 4000,
      'categoryIds': [dishes],
      'deliveryIncluded': false,
      'deliveryDays': [1, 3],
      'zoneIds': <String>[],
      'status': 'PUBLISHED',
      'expectedVersion': 0,
      'reason': 'Offre du midi',
    });
  });

  testWidgets(
    'modifier garde les valeurs lues ; une formule publiée se retire',
    (t) async {
      final sent = await planForm(t, record: plan(status: 'PUBLISHED'));
      expect(
        t
            .widget<FilterChip>(find.widgetWithText(FilterChip, 'mercredi'))
            .selected,
        isTrue,
      );
      await t.tap(find.widgetWithText(FilterChip, 'mercredi'));
      await t.tap(find.byType(DropdownButtonFormField<String>).last);
      await t.pumpAndSettle();
      expect(find.text('Brouillon'), findsNothing);
      await t.tap(find.text('Retirée').last);
      await t.pumpAndSettle();
      await f.enter(t, 'Motif (3 à 500 caractères)', 'Fin de l’offre');
      await f.press(t, 'Confirmer');
      final body = jsonDecode(sent.single.body) as Map<String, dynamic>;
      expect(sent.single.method, 'PATCH');
      expect(
        sent.single.url.path,
        endsWith('/admin/subscription-plans/${f.p}'),
      );
      expect(
        [
          body['expectedVersion'],
          body['status'],
          body['days'],
          body['deliveryDays'],
          body['deliveryIncluded'],
          body['categoryIds'],
        ],
        [
          4,
          'WITHDRAWN',
          7,
          [1],
          true,
          [dishes],
        ],
      );
    },
  );

  testWidgets('formule refusée : la raison du serveur est lisible', (t) async {
    await planForm(
      t,
      record: plan(),
      answer: (_) => http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'error': {
              'code': 'PLAN_INCOMPLETE',
              'message': 'Pour publier : un prix d’au moins 200 F.',
            },
          }),
        ),
        400,
        headers: {'content-type': 'application/json; charset=utf-8'},
      ),
    );
    await f.enter(t, 'Motif (3 à 500 caractères)', 'Essai');
    await f.press(t, 'Confirmer');
    expect(find.textContaining('un prix d’au moins 200 F'), findsOneWidget);
  });

  testWidgets('liste des formules : état en français, absente sans droit', (
    t,
  ) async {
    large(t);
    Future<void> open(Set<String> permissions) async {
      final api = f.apiFor(
        (r) async => f.ok({
          'items': r.url.path.endsWith('/subscription-plans')
              ? [plan(status: 'PUBLISHED')]
              : <dynamic>[],
          'hasMore': false,
        }),
      )..permissions = permissions;
      await t.pumpWidget(
        MaterialApp(
          key: ValueKey(permissions.length),
          home: Scaffold(
            body: OperationsPage(api: api, page: 11, role: 'ADMIN'),
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    await open({'marketing.read'});
    await t.tap(find.text('Formules').last);
    await t.pumpAndSettle();
    expect(find.text('Midi'), findsOneWidget);
    expect(find.text('Publiée'), findsOneWidget);
    expect(find.text('Modifier'), findsNothing);
    await open({});
    expect(find.text('Formules'), findsNothing);
  });

  testWidgets('fiche client : compteurs, puis remboursement avec motif', (
    t,
  ) async {
    large(t);
    final writes = <http.Request>[];
    Future<void> open(Set<String> permissions) async {
      final api = f.apiFor((r) async {
        if (r.method == 'POST') {
          writes.add(r);
          return f.ok({'id': f.p, 'status': 'MANUAL_REQUIRED'});
        }
        return r.url.path.endsWith('/admin/subscriptions')
            ? f.ok({
                'items': [subscription()],
              })
            : f.ok(customer());
      })..permissions = permissions;
      await t.pumpWidget(
        MaterialApp(
          key: ValueKey(permissions.length),
          home: Scaffold(
            body: CustomerDetail(api: api, id: f.c),
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    await open({'customers.read'});
    expect(find.textContaining('Midi · Actif'), findsOneWidget);
    expect(find.text('Du 04/01/2027 au 11/01/2027'), findsOneWidget);
    expect(
      find.text(
        'Repas : 3 disponibles (dont 1 reporté), 1 réservé, 2 consommés, 0 rendu',
      ),
      findsOneWidget,
    );
    expect(find.text('Rembourser la période'), findsNothing);
    await open({'customers.read', 'finance.refund'});
    await f.press(t, 'Rembourser la période');
    expect(find.textContaining('repas restants sont retirés'), findsOneWidget);
    await f.enter(t, 'Montant en XOF', '9001');
    await f.enter(t, 'Motif (3 à 500 caractères)', 'Geste commercial');
    await f.press(t, 'Confirmer');
    expect(writes, isEmpty);
    await f.enter(t, 'Montant en XOF', '5000');
    await f.press(t, 'Confirmer');
    expect(
      writes.single.url.path,
      endsWith('/admin/subscriptions/$period/refund'),
    );
    expect(jsonDecode(writes.single.body), {
      'amount': 5000,
      'reason': 'Geste commercial',
    });
  });

  testWidgets(
    'fiche client : abonnements illisibles, le reste du dossier s’affiche',
    (t) async {
      large(t);
      var fail = true;
      final api = f.apiFor((r) async {
        if (!r.url.path.endsWith('/admin/subscriptions')) {
          return f.ok(customer());
        }
        return fail ? http.Response('{}', 503) : f.ok({'items': <dynamic>[]});
      })..permissions = {'customers.read'};
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomerDetail(api: api, id: f.c),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Client synthétique'), findsOneWidget);
      fail = false;
      await f.press(t, 'Réessayer');
      expect(find.text('Aucun abonnement.'), findsOneWidget);
    },
  );

  testWidgets('commande : montant couvert et commande automatique', (t) async {
    final order = coveredOrder();
    await orderSheet(t, order);
    expect(find.text('Couvert par l’abonnement'), findsOneWidget);
    expect(find.text('Commande automatique'), findsOneWidget);
    expect(
      orderReceiptHtml(AdminOrderDetail.fromJson(order)),
      contains('Couvert par l’abonnement'),
    );
    final plain = orderReceiptHtml(AdminOrderDetail.fromJson(o.orderJson()));
    expect(plain, isNot(contains('Couvert')));
  });

  testWidgets('annuler après préparation : repas rendus, sauf choix expliqué', (
    t,
  ) async {
    final sent = await orderSheet(t, coveredOrder());
    await openCancel(t, 'Demande du client');
    expect(t.widget<CheckboxListTile>(mealsBox).value, isTrue);
    await t.tap(mealsBox);
    await t.pump();
    await confirmCancel(t);
    expect(
      find.textContaining('pourquoi les repas ne sont pas rendus'),
      findsOneWidget,
    );
    expect(sent, isEmpty);
    await t.enterText(find.byType(TextField).last, 'Plat déjà remis');
    await confirmCancel(t);
    expect(sent.single, {
      'reason': 'Plat déjà remis',
      'reasonCode': 'CUSTOMER_REQUEST',
      'returnMeals': false,
    });
  });

  testWidgets('client injoignable : la case est décochée d’avance', (t) async {
    final sent = await orderSheet(t, coveredOrder());
    await openCancel(t, 'Client injoignable');
    expect(t.widget<CheckboxListTile>(mealsBox).value, isFalse);
    await confirmCancel(t);
    expect(sent.single, {
      'reasonCode': 'CUSTOMER_UNREACHABLE',
      'returnMeals': false,
    });
  });

  testWidgets('avant la préparation, aucun choix : les repas sont rendus', (
    t,
  ) async {
    final sent = await orderSheet(t, coveredOrder(production: 'NOT_STARTED'));
    await openCancel(t, 'Demande du client');
    expect(mealsBox, findsNothing);
    expect(find.textContaining('repas inclus seront rendus'), findsOneWidget);
    await confirmCancel(t);
    expect(sent.single, {'reasonCode': 'CUSTOMER_REQUEST'});
  });

  testWidgets('rapports : « Abonnements encaissés » apparaît à part', (
    t,
  ) async {
    large(t);
    final report = reportFixture();
    (report['metrics'] as List).add({
      'key': 'subscriptionsCollected',
      'label': 'Abonnements encaissés',
      'value': 9000,
      'unit': 'XOF',
      'basis': 'Formules payées, moins remboursements.',
    });
    final api = f.apiFor((_) async => f.ok(report))
      ..permissions = {'reports.read'};
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ReportsPanel(api: api)),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Abonnements encaissés'), findsOneWidget);
    expect(find.text('Net encaissé'), findsOneWidget);
  });
}

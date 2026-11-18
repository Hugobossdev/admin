import 'package:miadounou_admin/features/shell/operation_records.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:miadounou_admin/features/crm/crm_write_form.dart';
import 'package:miadounou_admin/features/crm/customer_detail.dart';
import 'package:miadounou_admin/features/crm/support_panel.dart';
import 'package:miadounou_admin/features/shell/support_conversation.dart';

import 'package:miadounou_admin/features/shell/operations_page.dart';

import 'catalog_editor_test.dart' as f;
import 'kitchens_l07_test.dart' as h;

Map<String, dynamic> customerFixture({bool pii = true}) => {
  'id': f.c,
  'displayName': pii ? 'Client synthétique' : null,
  'email': pii ? 'synthetic@example.test' : null,
  'phone': null,
  'piiAvailable': pii,
  'active': true,
  'orderingBlocked': false,
  'customerVersion': 3,
  'customerTags': ['Suivi'],
  'createdAt': '2026-10-31T12:00:00Z',
  'activity': {'orders': 3, 'openTickets': 1},
  'resources': ['orders', 'notes', 'loyalty'],
  'loyalty': {
    'points': 600,
    'rewards': [
      {'label': 'Livraison offerte', 'points': 500, 'available': true},
    ],
  },
};
Map<String, dynamic> ticketFixture() => {
  'ticket': {
    'id': f.p,
    'userId': f.c,
    'subject': 'Commande synthétique en retard',
    'version': 4,
    'priority': 'HIGH',
    'escalated': true,
    'assigneeId': null,
    'status': 'OPEN',
  },
  'customer': {'id': f.c, 'displayName': 'Client synthétique'},
  'assignee': null,
  'order': null,
  'accountRequest': null,
};
void main() {
  testWidgets(
    'L08 signed points are explicit and retain exact uncertain request across reopen',
    (tester) async {
      final requests = <http.Request>[];
      final api = f.apiFor((r) async {
        requests.add(r);
        return requests.length == 1
            ? http.Response('{"message":"Timeout"}', 503)
            : f.ok({'id': f.r, 'balance': 550});
      })..permissions = {'loyalty.adjust'};
      await h.host(
        tester,
        (_) => CrmWriteForm(
          api: api,
          kind: 'points',
          path: '/admin/customers/${f.c}/loyalty-adjustments',
          initial: const {'expectedBalance': 600},
          title: 'Ajuster les points',
          permission: 'loyalty.adjust',
        ),
      );
      await tester.enterText(h.field('Motif'), 'Correction vérifiée');
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      expect(requests, isEmpty);
      await tester.enterText(h.field('Ajustement de points'), '0');
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      expect(requests, isEmpty);
      await tester.enterText(h.field('Ajustement de points'), '-50');
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      expect(find.text('Vérifier l’enregistrement'), findsOneWidget);
      expect(
        tester.widget<TextFormField>(h.field('Ajustement de points')).enabled,
        false,
      );
      await tester.tap(find.text('Fermer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ouvrir'));
      await tester.pumpAndSettle();
      expect(find.text('Correction vérifiée'), findsOneWidget);
      await tester.tap(find.text('Vérifier l’enregistrement'));
      await tester.pumpAndSettle();
      expect(requests, hasLength(2));
      expect(requests[0].body, requests[1].body);
      expect(
        requests[0].headers['Idempotency-Key'],
        requests[1].headers['Idempotency-Key'],
      );
      expect(jsonDecode(requests[0].body)['expectedBalance'], 600);
      expect(jsonDecode(requests[0].body)['points'], -50);
    },
  );
  testWidgets(
    'L08 context change freezes intervention and drops visible customer data',
    (tester) async {
      final api = f.apiFor(
        (r) async => f.ok(
          r.url.path.endsWith('/resources')
              ? {'items': [], 'hasMore': false}
              : customerFixture(),
        ),
      )..permissions = {'customers.read', 'customers.write'};
      await h.host(tester, (_) => CustomerDetail(api: api, id: f.c));
      expect(find.text('synthetic@example.test'), findsOneWidget);
      api.kitchenScope.select(f.b);
      await tester.pumpAndSettle();
      expect(find.text('synthetic@example.test'), findsNothing);
      expect(find.textContaining('Le contexte a changé'), findsOneWidget);
      await tester.tap(find.text('Fermer'));
      await tester.pumpAndSettle();
      await h.host(
        tester,
        (_) => CrmWriteForm(
          api: api,
          kind: 'note',
          path: '/admin/customers/${f.c}/notes',
          initial: const {},
          title: 'Note',
          permission: 'customers.write',
        ),
      );
      await tester.enterText(
        h.field('Note interne'),
        'Contenu privé temporaire',
      );
      api.sessionVersion.value++;
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Enregistrer'),
            )
            .onPressed,
        null,
      );
    },
  );
  testWidgets(
    'L08 CRM pages are fetched from server and read-only profile has no sensitive actions',
    (tester) async {
      final requests = <Uri>[];
      final api = f.apiFor((r) async {
        requests.add(r.url);
        return f.ok(
          r.url.path.endsWith('/resources')
              ? {'items': [], 'hasMore': r.url.queryParameters['page'] == '1'}
              : customerFixture(pii: false),
        );
      })..permissions = {'customers.read', 'loyalty.read', 'orders.read'};
      await h.host(tester, (_) => CustomerDetail(api: api, id: f.c));
      expect(find.text('Coordonnées masquées pour ce profil.'), findsOneWidget);
      expect(find.text('Ajouter une note'), findsNothing);
      expect(find.text('Gérer la restriction'), findsNothing);
      expect(find.text('Ajuster les points'), findsNothing);
      await tester.ensureVisible(find.text('Suivant'));
      await tester.tap(find.text('Suivant'));
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['page'], '2');
      await tester.ensureVisible(find.text('Mouvements de points'));
      await tester.tap(find.text('Mouvements de points'));
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['kind'], 'loyalty');
      expect(requests.last.queryParameters['page'], '1');
    },
  );
  testWidgets(
    'L08 support queue sends filters and account queue omits kitchen filter',
    (tester) async {
      final requests = <Uri>[];
      final api = f.apiFor((r) async {
        requests.add(r.url);
        return f.ok({'items': [], 'hasMore': false});
      })..permissions = {'support.read'};
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: SupportPanel(api: api, isAdmin: true)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Toutes les priorités'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Urgente').last);
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['priority'], 'URGENT');
      await tester.tap(find.text('Commandes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Compte et assistance générale').last);
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['kind'], 'account');
      expect(requests.last.queryParameters.containsKey('kitchenId'), false);
    },
  );
  testWidgets(
    'L08 eligible agents are paginated and management includes expected version',
    (tester) async {
      final requests = <http.Request>[];
      final api = f.apiFor((r) async {
        requests.add(r);
        return f.ok(
          r.method == 'GET'
              ? {
                  'items': [
                    {
                      'id': r.url.queryParameters['page'] == '1' ? f.a : f.b,
                      'displayName': r.url.queryParameters['page'] == '1'
                          ? 'Agent A'
                          : 'Agent B',
                    },
                  ],
                  'hasMore': r.url.queryParameters['page'] == '1',
                }
              : {'id': f.p, 'version': 5},
        );
      })..permissions = {'support.write'};
      await h.host(
        tester,
        (_) => CrmWriteForm(
          api: api,
          kind: 'support',
          path: '/admin/support/tickets/${f.p}/management',
          initial: const {
            'expectedVersion': 4,
            'priority': 'HIGH',
            'escalated': true,
            'assigneeId': f.a,
          },
          title: 'Organiser le suivi',
          permission: 'support.write',
        ),
      );
      await tester.tap(find.text('Suivant'));
      await tester.pumpAndSettle();
      expect(requests.last.url.queryParameters['page'], '2');
      expect(find.text('Agent sélectionné (hors page)'), findsOneWidget);
      await tester.enterText(h.field('Motif'), 'Poursuite du suivi');
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      final body = jsonDecode(requests.last.body);
      expect(body['expectedVersion'], 4);
      expect(body['assigneeId'], f.a);
      expect(body['priority'], 'HIGH');
      expect(body['escalated'], true);
    },
  );
  testWidgets(
    'L08 late conversation response cannot restore data after scope changes',
    (tester) async {
      final response = Completer<http.Response>();
      final api = f.apiFor((r) => response.future)
        ..permissions = {'support.read', 'support.write'};
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SupportConversation(
              api: api,
              id: f.p,
              detail: ticketFixture(),
            ),
          ),
        ),
      );
      await tester.pump();
      api.kitchenScope.select(f.b);
      response.complete(
        f.ok({
          'items': [
            {'id': f.r, 'body': 'Private late message'},
          ],
          'nextCursor': null,
        }),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Private late message'), findsNothing);
      expect(find.textContaining('Client synthétique'), findsNothing);
      expect(find.text('Répondre'), findsNothing);
    },
  );
  testWidgets(
    'L08 definite server conflict stays visible and permits a new reviewed request',
    (tester) async {
      final api = f.apiFor(
        (r) async => http.Response(
          '{"error":{"code":"CONFLICT","message":"Le dossier a changé. Actualise la fiche."}}',
          409,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      )..permissions = {'customers.write'};
      await h.host(
        tester,
        (_) => CrmWriteForm(
          api: api,
          kind: 'note',
          path: '/admin/customers/${f.c}/notes',
          initial: const {},
          title: 'Note',
          permission: 'customers.write',
        ),
      );
      await tester.enterText(h.field('Note interne'), 'Note synthétique');
      await tester.enterText(h.field('Motif'), 'Motif synthétique');
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      expect(
        find.text('Le dossier a changé. Actualise la fiche.').hitTestable(),
        findsOneWidget,
      );
      expect(find.text('Vérifier l’enregistrement'), findsNothing);
      expect(
        tester.widget<TextFormField>(h.field('Note interne')).enabled,
        true,
      );
    },
  );
  testWidgets(
    'L08 masked coordinates are distinguished from missing data in the customer list',
    (tester) async {
      final api = f.apiFor(
        (r) async => f.ok({
          'items': [customerFixture(pii: false)],
          'total': 1,
          'hasMore': false,
        }),
      )..permissions = {'customers.read'};
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OperationsPage(api: api, page: 10, role: 'ADMIN'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Nom : Masqué pour ce profil'), findsOneWidget);
      expect(find.text('Email : Masqué pour ce profil'), findsOneWidget);
      expect(find.text('Téléphone : Masqué pour ce profil'), findsOneWidget);
      expect(find.text('Identifiant : ${shortenIds(f.c)}'), findsOneWidget);
    },
  );
  for (final kind in ['note', 'points', 'tags', 'support']) {
    testWidgets('L08 mobile $kind validation remains visible', (tester) async {
      var writes = 0;
      final api = f.apiFor((r) async {
        if (r.method != 'GET') writes++;
        return f.ok({'items': [], 'hasMore': false});
      })..permissions = {'customers.write', 'loyalty.adjust', 'support.write'};
      await h.host(
        tester,
        (_) => CrmWriteForm(
          api: api,
          kind: kind,
          path: kind == 'support'
              ? '/admin/support/tickets/${f.p}/management'
              : '/admin/customers/${f.c}/notes',
          initial: const {'expectedBalance': 100, 'expectedVersion': 1},
          title: 'Intervention',
          permission: kind == 'points'
              ? 'loyalty.adjust'
              : kind == 'support'
              ? 'support.write'
              : 'customers.write',
        ),
      );
      tester.view.physicalSize = const Size(360, 800);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      expect(writes, 0);
      expect(
        find
            .text('Corrige le champ indiqué avant d’enregistrer.')
            .hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), null);
    });
  }
}

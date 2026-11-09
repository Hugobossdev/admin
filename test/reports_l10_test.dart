import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:miadounou_admin/features/reports/reports_page.dart';
import 'package:miadounou_admin/features/orders/record_history.dart';
import 'package:miadounou_admin/features/orders/catalog_advanced.dart';

import 'catalog_editor_test.dart' as f;
import 'kitchens_l07_test.dart' as h;

Map<String, dynamic> reportFixture({String kitchen = f.a}) => {
  'kitchenId': kitchen,
  'scopeLabel': 'Cuisine synthétique',
  'generatedAt': '2026-10-31T10:00:00Z',
  'definitionVersion': 'l10-v1',
  'period': {
    'from': '2026-10-20T00:00:00Z',
    'to': '2026-10-21T23:59:59.999Z',
    'timeZone': 'Africa/Abidjan',
    'label': '20–21 octobre 2026 (Africa/Abidjan)',
  },
  'metrics': [
    {
      'key': 'orders',
      'label': 'Commandes créées',
      'value': 108,
      'unit': 'commandes',
      'basis': 'Date de création, tous états.',
    },
    {
      'key': 'netCollected',
      'label': 'Net encaissé',
      'value': -1000,
      'unit': 'XOF',
      'basis':
          'Encaissements moins remboursements confirmés ; peut être négatif.',
    },
    {
      'key': 'margin',
      'label': 'Marge historique',
      'value': null,
      'unit': 'XOF',
      'basis': 'Coûts historiques indisponibles.',
    },
  ],
  'previous': {
    'period': {
      'from': '2026-10-18T00:00:00Z',
      'to': '2026-10-19T23:59:59.999Z',
      'timeZone': 'Africa/Abidjan',
      'label': '18–19 octobre 2026 (Africa/Abidjan)',
    },
    'metrics': [
      {'key': 'orders', 'value': 90},
      {'key': 'netCollected', 'value': 10000},
      {'key': 'margin', 'value': null},
    ],
  },
  'currentSnapshot': [
    {
      'key': 'stockValue',
      'label': 'Valeur du stock courant',
      'value': 25000,
      'unit': 'XOF',
      'basis': 'Coût courant ; hors période.',
    },
  ],
  'distributions': [
    {
      'label': 'Production',
      'items': [
        {'label': 'READY', 'count': 10},
      ],
    },
  ],
  'limitations': [
    'Comparaison avec un intervalle de même durée ; aucun coût historique estimé.',
  ],
};
Map<String, dynamic> advancedFixture() => {
  'id': f.p,
  'kitchenId': f.a,
  'name': 'Gâteau synthétique',
  'version': 7,
  'status': 'DRAFT',
  'tags': ['anniversaire'],
  'modifierGroups': [
    {
      'id': 'decoration',
      'title': 'Décorations',
      'options': [
        {'id': 'message', 'label': 'Message'},
        {'id': 'large', 'label': 'Grande taille'},
      ],
    },
  ],
  'metadata': {
    'cakeBuilder': {
      'minimumLeadHours': 24,
      'maximumAdvanceDays': 30,
      'messageMaxLength': 40,
      'notesMaxLength': 200,
      'messageOptionId': 'message',
      'decorationGroupId': 'decoration',
      'quoteDecorationCount': 2,
      'quoteSizeOptionIds': ['large'],
    },
  },
};
void main() {
  testWidgets(
    'L10 report error clears stale data and retries in selected kitchen',
    (t) async {
      var fail = false;
      final api = f.apiFor((r) async {
        expect(r.url.queryParameters['kitchenId'], f.a);
        return fail ? http.Response('{}', 503) : f.ok(reportFixture());
      })..permissions = {'reports.read'};
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ReportsPanel(api: api)),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Commandes créées'), findsOneWidget);
      expect(find.text('Exporter'), findsNothing);
      fail = true;
      await t.tap(find.byTooltip('Actualiser'));
      await t.pumpAndSettle();
      expect(find.text('Commandes créées'), findsNothing);
      fail = false;
      await t.tap(find.byTooltip('Actualiser'));
      await t.pumpAndSettle();
      expect(find.text('Commandes créées'), findsOneWidget);
    },
  );
  testWidgets(
    'L10 export downloads bytes using frozen dates and explicit reason',
    (t) async {
      http.Request? sent;
      String? downloaded;
      final api = f.apiFor((r) async {
        if (r.method == 'POST') {
          sent = r;
          return f.ok({
            'id': f.r,
            'filename': 'test.csv',
            'mimeType': 'text/csv',
            'rowCount': 3,
            'contentBase64': base64Encode(utf8.encode('épreuve')),
          });
        }
        return f.ok(reportFixture());
      })..permissions = {'reports.read', 'reports.export'};
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReportsPanel(
              api: api,
              download: (name, mime, bytes) {
                downloaded = utf8.decode(bytes);
              },
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Exporter'));
      await t.pumpAndSettle();
      await t.tap(find.text('Télécharger'));
      await t.pumpAndSettle();
      expect(sent, isNull);
      await t.enterText(
        find.widgetWithText(TextFormField, 'Motif de l’export'),
        'Recette synthétique',
      );
      await t.tap(find.text('Télécharger'));
      await t.pumpAndSettle();
      final body = jsonDecode(sent!.body) as Map;
      expect(body['from'], reportFixture()['period']['from']);
      expect(body['kitchenId'], f.a);
      expect(downloaded, 'épreuve');
      expect(find.textContaining('3 lignes'), findsOneWidget);
    },
  );
  test('L10 global report export is allowed despite read-only global kitchen selection', () async {
    final api = f.apiFor((r) async {
      expect(jsonDecode(r.body)['kitchenId'], isNull);
      return f.ok({'id': f.r});
    })..permissions = {'reports.read', 'reports.export'};
    api.kitchenScope.select(null);
    await api.post(
      '/admin/reports/export',
      authenticated: true,
      body: {'dataset': 'summary', 'format': 'csv', 'reason': 'Test global'},
    );
  });
  testWidgets('L10 late report response is discarded after kitchen changes', (
    t,
  ) async {
    final delayed = Completer<http.Response>();
    final api = f.apiFor(
      (r) async => r.url.queryParameters['kitchenId'] == f.a
          ? delayed.future
          : f.ok({
              ...reportFixture(kitchen: f.b),
              'scopeLabel': 'Nouvelle cuisine',
            }),
    )..permissions = {'reports.read'};
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ReportsPanel(api: api)),
      ),
    );
    await t.pump();
    api.kitchenScope.select(f.b);
    await t.pumpAndSettle();
    delayed.complete(
      f.ok({...reportFixture(), 'scopeLabel': 'Ancienne cuisine'}),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('Ancienne cuisine'), findsNothing);
    expect(find.textContaining('Nouvelle cuisine'), findsOneWidget);
  });
  testWidgets(
    'L10 histories page beyond 100 and omit unauthorized financial sections',
    (t) async {
      final pages = <String?>[];
      final api = f.apiFor((r) async {
        pages.add(r.url.queryParameters['page']);
        return f.ok({
          'items': [
            {
              'id': f.p,
              'createdAt': '2026-10-20T10:00:00Z',
              'label': 'Commande confirmée',
              'detail': 'Événement synthétique',
            },
          ],
          'total': 108,
          'hasMore': true,
        });
      })..permissions = {'orders.read'};
      await h.host(t, (_) => RecordHistory(api: api, id: f.p));
      expect(find.textContaining('108 éléments'), findsOneWidget);
      await t.tap(find.text('Suivant'));
      await t.pumpAndSettle();
      expect(pages, ['1', '2']);
      await t.tap(find.text('Chronologie'));
      await t.pumpAndSettle();
      expect(find.text('Paiements'), findsNothing);
      expect(find.text('Service client'), findsNothing);
    },
  );
  testWidgets(
    'L10 catalogue uncertain save replays the exact body and idempotency key',
    (t) async {
      final writes = <http.Request>[];
      final api = f.apiFor((r) async {
        writes.add(r);
        return writes.length == 1
            ? http.Response('{}', 503)
            : f.ok({'id': f.p, 'version': 8});
      });
      await h.host(
        t,
        (_) => CatalogAdvancedDialog(api: api, product: advancedFixture()),
      );
      await f.enter(t, 'Motif de la modification', 'Contraintes revues');
      await t.tap(find.text('Enregistrer'));
      await t.pumpAndSettle();
      expect(find.text('Vérifier l’envoi initial'), findsOneWidget);
      await t.tap(find.text('Vérifier l’envoi initial'));
      await t.pumpAndSettle();
      expect(writes.length, 2);
      expect(writes[0].body, writes[1].body);
      expect(
        writes[0].headers['idempotency-key'],
        writes[1].headers['idempotency-key'],
      );
      final body = jsonDecode(writes[0].body);
      expect(body['expectedVersion'], 7);
      expect(body['cake']['minimumLeadHours'], 24);
    },
  );
  testWidgets('L10 catalogue blocks edits after identity context changes', (
    t,
  ) async {
    final api = f.apiFor((_) async => throw StateError('No write expected'));
    await h.host(
      t,
      (_) => CatalogAdvancedDialog(api: api, product: advancedFixture()),
    );
    api.kitchenScope.select(f.b);
    await t.pumpAndSettle();
    expect(find.textContaining('Le contexte a changé'), findsOneWidget);
    expect(find.text('Enregistrer'), findsNothing);
  });
  for (final action in ['publish', 'withdraw']) {
    testWidgets(
      'L10 pending $action is resumed explicitly with its original action, version and key',
      (t) async {
        final writes = <http.Request>[];
        final api = f.apiFor((r) async {
          writes.add(r);
          return writes.length == 1
              ? http.Response('{}', 503)
              : f.ok({'id': f.p, 'version': 9});
        });
        try {
          await api.saveRecoverable(
            'POST',
            '/admin/catalog/products/${f.p}/publication',
            {
              'expectedVersion': 7,
              'action': action,
              'reason': 'Décision initiale',
            },
          );
        } catch (_) {}
        await h.host(
          t,
          (_) => CatalogAdvancedDialog(
            api: api,
            product: {
              ...advancedFixture(),
              'version': 8,
              'status': action == 'publish' ? 'ACTIVE' : 'DRAFT',
            },
          ),
        );
        expect(find.text('Publier'), findsNothing);
        expect(find.text('Retirer de la vente'), findsNothing);
        expect(find.text('Enregistrer'), findsNothing);
        await t.tap(
          find.text(
            action == 'publish'
                ? 'Vérifier la publication'
                : 'Vérifier le retrait',
          ),
        );
        await t.pumpAndSettle();
        expect(
          find.text(
            action == 'publish'
                ? 'Vérifier la publication initiale'
                : 'Vérifier le retrait initial',
          ),
          findsOneWidget,
        );
        await t.tap(find.text('Vérifier l’envoi initial'));
        await t.pumpAndSettle();
        expect(writes.length, 2);
        expect(writes[1].body, writes[0].body);
        expect(
          writes[1].headers['idempotency-key'],
          writes[0].headers['idempotency-key'],
        );
      },
    );
  }
  testWidgets(
    'L10 read-only catalogue exposes readable values without editable fields or writes',
    (t) async {
      final api = f.apiFor((_) async => throw StateError('No write expected'))
        ..permissions = {'catalog.read'};
      await h.host(
        t,
        (_) => CatalogAdvancedDialog(api: api, product: advancedFixture()),
      );
      for (final field in t.widgetList<EditableText>(
        find.byType(EditableText),
      )) {
        expect(field.readOnly, isTrue);
      }
      expect(find.text('Activée'), findsOneWidget);
      expect(find.text('Enregistrer'), findsNothing);
      expect(find.text('Publier'), findsNothing);
    },
  );
}

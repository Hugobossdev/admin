import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/core/operations_api.dart';
import 'package:miadounou_admin/features/shell/operation_actions.dart';
import 'package:miadounou_admin/features/shell/operation_form.dart';
import 'package:miadounou_admin/features/shell/operations_page.dart';

http.Response ok(Object data) => http.Response(
  jsonEncode({'data': data}),
  200,
  headers: {'content-type': 'application/json'},
);
const row = {
  'id': 'kitchen-test',
  'name': 'Cuisine synthétique',
  'address': 'Adresse test',
  'capacity': 100,
  'active': true,
  'updatedAt': '2026-10-20T10:00:00.000Z',
};

void main() {
  test('management preserves the selector contract and carries the concurrency token', () {
    expect(operationResources[6]!.first.path, '/admin/kitchen-management');
    final create = operationsFor(
      '/admin/kitchen-management',
      null,
      'ADMIN',
    ).single;
    expect(create.fields.any((f) => f.key == 'active'), isFalse);
    final edit = operationsFor(
      '/admin/kitchen-management',
      row,
      'ADMIN',
    ).single;
    expect(edit.defaults['expectedUpdatedAt'], row['updatedAt']);
    expect(edit.permission, 'kitchens.write');
    expect(operationsFor('/admin/kitchen-management', row, 'STAFF'), isEmpty);
  });

  testWidgets('auditor sees active status but no kitchen write action', (
    tester,
  ) async {
    final api =
        AdminApiClient(
            baseUrl: 'http://localhost/api/v1',
            client: MockClient(
              (r) async => ok({
                'items': [row],
                'hasMore': false,
              }),
            ),
          )
          ..accessToken = 'synthetic'
          ..permissions = {'kitchens.read'};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OperationsPage(api: api, page: 6, role: 'ADMIN'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Cuisine : Cuisine synthétique'), findsOneWidget);
    expect(find.text('Modifier la cuisine'), findsNothing);
    expect(find.text('Nouvelle cuisine (inactive)'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'conflict stays visible and a network uncertainty prevents a second submission',
    (tester) async {
      var writes = 0;
      final keys = <String?>[];
      final api = AdminApiClient(
        baseUrl: 'http://localhost/api/v1',
        client: MockClient((r) async {
          writes++;
          keys.add(r.headers['idempotency-key']);
          final payload = jsonDecode(r.body) as Map;
          expect(payload['expectedUpdatedAt'], row['updatedAt']);
          expect(payload.containsKey('schedules'), isFalse);
          return http.Response(
            jsonEncode({
              'error': {
                'code': writes == 1 ? 'CONFLICT' : 'UNAVAILABLE',
                'message': writes == 1
                    ? 'La cuisine a changé.'
                    : 'Indisponible',
              },
            }),
            writes == 1 ? 409 : 503,
            headers: {'content-type': 'application/json'},
          );
        }),
      )..accessToken = 'synthetic';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OperationDialog(
              api: api,
              action: operationsFor(
                '/admin/kitchen-management',
                row,
                'ADMIN',
              ).single,
              record: {...row, 'reason': 'Recette synthétique'},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirmer'));
      await tester.pumpAndSettle();
      expect(find.text('La cuisine a changé.'), findsOneWidget);
      await tester.tap(find.text('Confirmer'));
      await tester.pumpAndSettle();
      expect(writes, 2);
      expect(keys.first, keys.last);
      expect(find.textContaining('Résultat incertain.'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Confirmer'),
            )
            .onPressed,
        isNull,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'successful edit refreshes the active selector and removes a disabled kitchen',
    (tester) async {
      var saved = false;
      final api =
          AdminApiClient(
              baseUrl: 'http://localhost/api/v1',
              client: MockClient((r) async {
                if (r.method == 'PUT') {
                  saved = true;
                  return ok({...row, 'active': false});
                }
                if (r.url.path.endsWith('/kitchens')) {
                  return ok({'items': [], 'hasMore': false});
                }
                return ok({
                  'items': [row],
                  'hasMore': false,
                });
              }),
            )
            ..accessToken = 'synthetic'
            ..permissions = {'kitchens.read', 'kitchens.write'};
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OperationsPage(api: api, page: 6, role: 'ADMIN'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Modifier la cuisine'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Motif (3 à 500 caractères)'),
        'Recette synthétique',
      );
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirmer'));
      await tester.pumpAndSettle();
      expect(saved, isTrue);
      expect(api.kitchenScope.configured, isTrue);
      expect(api.kitchenScope.hasAccess, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

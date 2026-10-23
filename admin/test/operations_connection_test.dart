import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/core/operations_api.dart';
import 'package:miadounou_admin/features/shell/operations_page.dart';
import 'package:miadounou_admin/features/shell/support_conversation.dart';
import 'package:miadounou_admin/features/shell/operation_form.dart';
import 'package:miadounou_admin/features/shell/operation_actions.dart';

http.Response ok(dynamic data) => http.Response(
  jsonEncode({'data': data}),
  200,
  headers: {'content-type': 'application/json'},
);

void main() {
  testWidgets(
    'a form closes after token refresh without creating a duplicate write',
    (tester) async {
      var effects = 0;
      bool? saved;
      final payloads = <String>[];
      final keys = <String?>[];
      final api =
          AdminApiClient(
              baseUrl: 'http://localhost/api/v1',
              client: MockClient((r) async {
                if (r.url.path.endsWith('/auth/refresh'))
                  return ok({
                    'accessToken': 'fresh',
                    'refreshToken': 'rotated',
                  });
                expect(r.url.path, '/api/v1/admin/suppliers');
                payloads.add(r.body);
                keys.add(r.headers['idempotency-key']);
                if (r.headers['authorization'] == 'Bearer expired') {
                  return http.Response(
                    jsonEncode({
                      'error': {
                        'code': 'UNAUTHENTICATED',
                        'message': 'Expired',
                      },
                    }),
                    401,
                    headers: {'content-type': 'application/json'},
                  );
                }
                effects++;
                return ok({'id': 'supplier'});
              }),
            )
            ..accessToken = 'expired'
            ..refreshToken = 'refresh'
            ..permissions = {'purchases.write'};
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: FilledButton(
                onPressed: () async {
                  saved = await showDialog<bool>(
                    context: context,
                    builder: (_) => OperationDialog(
                      api: api,
                      action: const OperationAction(
                        'Créer le fournisseur',
                        '/admin/suppliers',
                        'purchases.write',
                        supplierFields,
                      ),
                      record: const {
                        'name': 'Fournisseur',
                        'phone': '+22890000000',
                        'active': true,
                      },
                    ),
                  );
                },
                child: const Text('Ouvrir'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Ouvrir'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirmer'));
      await tester.pumpAndSettle();
      expect(saved, isTrue);
      expect(effects, 1);
      expect(payloads, hasLength(2));
      expect(payloads.first, payloads.last);
      expect(keys.first, keys.last);
      expect(find.text('Confirmer'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  test(
    'a restricted profile can sign in without requesting a forbidden dashboard',
    () async {
      final seen = <String>[];
      final api = AdminApiClient(
        baseUrl: 'http://localhost:3000/api/v1',
        client: MockClient((r) async {
          seen.add(r.url.path);
          return switch (r.url.path) {
            '/api/v1/admin/auth/login' => ok({
              'accessToken': 'access',
              'refreshToken': 'refresh',
            }),
            '/api/v1/me' => ok({
              'id': 'staff',
              'displayName': 'Préparation',
              'role': 'STAFF',
              'kitchenId': 'kitchen',
            }),
            '/api/v1/admin/capabilities' => ok({
              'permissions': [
                'orders.read',
                'production.read',
                'production.write',
              ],
            }),
            '/api/v1/admin/kitchens' => ok({
              'items': [
                {'id': 'kitchen', 'name': 'Cuisine'},
              ],
              'hasMore': false,
            }),
            _ => throw StateError('Unexpected request ${r.url.path}'),
          };
        }),
      );
      final session = AdminSessionController(api);
      await session.signIn(
        email: 'test@example.test',
        password: 'test-password',
        totp: '123456',
      );
      expect(session.state, AdminSessionState.authenticated);
      expect(api.allows('production.write'), isTrue);
      expect(api.allows('dashboard.read'), isFalse);
      expect(seen, isNot(contains('/api/v1/admin/dashboard')));
      session.dispose();
    },
  );

  test(
    'dispatch uses offset pagination, a sentinel row and the selected kitchen',
    () async {
      final api = AdminApiClient(
        baseUrl: 'http://localhost/api/v1',
        client: MockClient((r) async {
          expect(r.url.queryParameters, {
            'limit': '26',
            'offset': '25',
            'kitchenId': 'a',
          });
          return ok(List.generate(26, (i) => {'id': 'mission-$i'}));
        }),
      )..accessToken = 'token';
      api.kitchenScope.configure([
        const AdminDashboardKitchen(id: 'a', name: 'A'),
      ], role: 'ADMIN');
      final result = await api.fetchResource(
        operationResources[7]!.single,
        page: 2,
      );
      expect(result.items, hasLength(25));
      expect(result.hasMore, isTrue);
    },
  );

  test('a support response from the previous kitchen is rejected', () async {
    final response = Completer<http.Response>();
    final api = AdminApiClient(
      baseUrl: 'http://localhost/api/v1',
      client: MockClient((r) => response.future),
    )..accessToken = 'token';
    api.kitchenScope.configure([
      const AdminDashboardKitchen(id: 'a', name: 'A'),
      const AdminDashboardKitchen(id: 'b', name: 'B'),
    ], role: 'ADMIN');
    final request = api.fetchResource(
      operationResources[17]!.firstWhere(
        (r) => r.path == '/admin/support/tickets',
      ),
    );
    final assertion = expectLater(
      request,
      throwsA(
        isA<AdminApiException>().having(
          (e) => e.code,
          'code',
          'KITCHEN_CONTEXT_CHANGED',
        ),
      ),
    );
    api.kitchenScope.select('b');
    response.complete(ok({'items': [], 'hasMore': false}));
    await assertion;
  });

  testWidgets(
    'support follows server cursors and never sends a page parameter',
    (tester) async {
      final requests = <Uri>[];
      final api = AdminApiClient(
        baseUrl: 'http://localhost/api/v1',
        client: MockClient((r) async {
          requests.add(r.url);
          expect(r.url.queryParameters.containsKey('page'), isFalse);
          return ok({
            'items': [
              {
                'id': 'message',
                'body': requests.length == 1
                    ? 'Premier message'
                    : 'Message suivant',
              },
            ],
            'nextCursor': requests.length == 1 ? 'cursor-1' : null,
          });
        }),
      )..accessToken = 'token';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SupportConversation(api: api, id: 'ticket', detail: const {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Premier message'), findsOneWidget);
      await tester.tap(find.text('Suivant'));
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['cursor'], 'cursor-1');
      expect(find.textContaining('Message suivant'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('a forbidden module never fetches private records', (
    tester,
  ) async {
    var requests = 0;
    final api =
        AdminApiClient(
            baseUrl: 'http://localhost/api/v1',
            client: MockClient((r) async {
              requests++;
              return ok({});
            }),
          )
          ..accessToken = 'token'
          ..permissions = {'production.read'};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OperationsPage(api: api, page: 10, role: 'STAFF'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Permission insuffisante pour ce module.'),
      findsOneWidget,
    );
    expect(requests, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

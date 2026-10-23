import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';

http.Response ok(Object data) => http.Response(jsonEncode({'data': data}), 200);
void main() {
  for (final status in [409, 503]) {
    test(
      'auditeur remains authenticated after dashboard $status, without fabricated data',
      () async {
        var logouts = 0;
        final api = AdminApiClient(
          baseUrl: 'http://localhost/api/v1',
          client: MockClient((r) async {
            if (r.url.path.endsWith('/auth/login')) {
              return ok({'accessToken': 'test', 'refreshToken': 'refresh'});
            }
            if (r.url.path.endsWith('/me')) {
              return ok({
                'id': 'audit-user',
                'role': 'ADMIN',
                'displayName': 'Auditeur',
              });
            }
            if (r.url.path.endsWith('/capabilities')) {
              return ok({
                'permissions': ['dashboard.read', 'finance.read'],
              });
            }
            if (r.url.path.endsWith('/kitchens')) {
              return ok({
                'items': [
                  {'id': 'k', 'name': 'Cuisine'},
                ],
                'hasMore': false,
              });
            }
            if (r.url.path.endsWith('/dashboard')) {
              return http.Response(
                jsonEncode({
                  'error': {
                    'code': 'CONFLICT',
                    'message': 'Dashboard temporairement indisponible',
                  },
                }),
                status,
              );
            }
            if (r.url.path.endsWith('/logout')) {
              logouts++;
              return ok({'success': true});
            }
            throw StateError('Unexpected request');
          }),
        );
        final session = AdminSessionController(api);
        await session.signIn(
          email: 'audit@example.test',
          password: 'synthetic',
          totp: '123456',
        );
        expect(session.state, AdminSessionState.authenticated);
        expect(api.accessToken, 'test');
        expect(logouts, 0);
        expect(session.error, isNull);
        expect(session.dashboard, isNull);
        expect(session.dashboardError, 'Dashboard temporairement indisponible');
        expect(api.allows('finance.read'), true);
        expect(api.allows('finance.payout'), false);
        await session.signOut();
        expect(session.dashboardError, isNull);
        session.dispose();
      },
    );
  }
  test('dashboard permission refusal still invalidates the session', () async {
    var dashboardRequested = false;
    final api = AdminApiClient(
      baseUrl: 'http://localhost/api/v1',
      client: MockClient((r) async {
        if (r.url.path.endsWith('/auth/login')) {
          return ok({'accessToken': 'test', 'refreshToken': 'refresh'});
        }
        if (r.url.path.endsWith('/me')) {
          return ok({'id': 'audit-user', 'role': 'ADMIN'});
        }
        if (r.url.path.endsWith('/capabilities')) {
          return ok({
            'permissions': ['dashboard.read'],
          });
        }
        if (r.url.path.endsWith('/kitchens')) {
          return ok({
            'items': [
              {'id': 'k', 'name': 'Cuisine'},
            ],
            'hasMore': false,
          });
        }
        if (r.url.path.endsWith('/dashboard')) {
          dashboardRequested = true;
          return http.Response('{}', 403);
        }
        return ok({'success': true});
      }),
    );
    final session = AdminSessionController(api);
    await session.signIn(
      email: 'audit@example.test',
      password: 'synthetic',
      totp: '123456',
    );
    expect(dashboardRequested, true);
    expect(session.state, AdminSessionState.signedOut);
    expect(api.accessToken, isNull);
    session.dispose();
  });
}

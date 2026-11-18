import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';

http.Response ok(dynamic data) => http.Response(
  jsonEncode({'data': data}),
  200,
  headers: {'content-type': 'application/json'},
);

void main() {
  test('an expiring access token is renewed before the request, without a 401', () async {
    final calls = <String>[];
    final api = AdminApiClient(
      baseUrl: 'http://localhost/api/v1',
      client: MockClient((r) async {
        calls.add('${r.url.path} ${r.headers['authorization'] ?? '-'}');
        if (r.url.path.endsWith('/admin/auth/login')) {
          return ok({'accessToken': 'old', 'refreshToken': 'r1', 'expiresIn': 0});
        }
        if (r.url.path.endsWith('/auth/refresh')) {
          return ok({'accessToken': 'new', 'refreshToken': 'r2', 'expiresIn': 900});
        }
        if (r.headers['authorization'] != 'Bearer new') {
          return http.Response('{"error":{"code":"UNAUTHENTICATED"}}', 401);
        }
        return ok({'id': 'me'});
      }),
    );
    await api.login(email: 'a@b.c', password: 'x', totp: '000000');
    await api.get('/me', authenticated: true);
    await api.get('/me', authenticated: true);
    expect(calls, [
      '/api/v1/admin/auth/login -',
      '/api/v1/auth/refresh -',
      '/api/v1/me Bearer new',
      '/api/v1/me Bearer new',
    ]);
  });
}

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/core/operations_api.dart';
import 'package:miadounou_admin/features/shell/operation_actions.dart';

void main() {
  test(
    'only pending proposals expose pricing; decision carries reviewed version',
    () {
      final actions = operationsFor('/admin/cake-quotes', {
        'id': 'q',
        'status': 'REQUESTED',
        'version': 7,
      }, 'ADMIN');
      expect(actions.length, 2);
      expect(actions.first.defaults, {
        'expectedVersion': 7,
        'decision': 'OFFERED', 'recipeConfirmed': false,
      });
      expect(actions.first.permission, 'catalog.write');
      expect(actions.last.defaults['decision'], 'REJECTED');
      for (final state in ['OFFERED', 'ACCEPTED', 'REJECTED']) {
        expect(
          operationsFor('/admin/cake-quotes', {
            'id': 'q',
            'status': state,
          }, 'ADMIN'),
          isEmpty,
        );
      }
    },
  );
  test(
    'proposal list adds kitchen filter and rejects late response after switch',
    () async {
      final response = Completer<http.Response>();
      final requests = <http.Request>[];
      final api = AdminApiClient(
        baseUrl: 'http://localhost/api/v1',
        client: MockClient((r) {
          requests.add(r);
          return response.future;
        }),
      )..accessToken = 'test';
      api.kitchenScope.configure([
        const AdminDashboardKitchen(id: 'a', name: 'A'),
        const AdminDashboardKitchen(id: 'b', name: 'B'),
      ], role: 'ADMIN');
      final future = api.fetchResource(
        operationResources[17]!.firstWhere(
          (r) => r.path == '/admin/cake-quotes',
        ),
      );
      final assertion = expectLater(
        future,
        throwsA(
          isA<AdminApiException>().having(
            (e) => e.code,
            'code',
            'KITCHEN_CONTEXT_CHANGED',
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(requests.single.url.queryParameters['kitchenId'], 'a');
      api.kitchenScope.select('b');
      response.complete(
        http.Response(
          jsonEncode({
            'data': {'items': [], 'hasMore': false},
          }),
          200,
          headers: {'content-type': 'application/json'},
        ),
      );
      await assertion;
    },
  );
}

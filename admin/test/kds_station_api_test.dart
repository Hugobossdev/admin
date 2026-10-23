import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';

void main() {
  test('station and task state survive pagination and refresh', () async {
    final requests = <Uri>[];
    final api = AdminApiClient(
      baseUrl: 'https://api.example.test/api/v1',
      client: MockClient((request) async {
        requests.add(request.url);
        final p = int.parse(request.url.queryParameters['page']!);
        return http.Response(
          jsonEncode({
            'data': {
              'items': List.generate(
                (51 - (p - 1) * 25).clamp(0, 25),
                (index) => {
                  'id': 'ticket-$p-$index',
                  'orderId': 'order-$index',
                  'status': 'PREPARING',
                },
              ),
              'total': 51,
              'page': p,
              'limit': 25,
              'hasMore': p < 3,
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    )..accessToken = 'test';
    api.kitchenScope.configure(const [
      AdminDashboardKitchen(id: 'kitchen-test', name: 'Test'),
    ], role: 'ADMIN');
    final controller = AdminKdsController(api);
    await controller.stationChanged(' cuisson ');
    await controller.taskStateChanged('blocked');
    await controller.goToPage(2);
    await controller.load();
    expect(requests.last.queryParameters['station'], 'CUISSON');
    expect(requests.last.queryParameters['taskState'], 'blocked');
    expect(requests.last.queryParameters['page'], '2');
    await controller.stationChanged('');
    expect(requests.last.queryParameters.containsKey('station'), isFalse);
    expect(requests.last.queryParameters['page'], '1');
    controller.dispose();
  });
}

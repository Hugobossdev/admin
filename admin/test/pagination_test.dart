import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';

void main() {
  test('category selectors receive categories beyond the first 100', () async {
    final pages = <int>[];
    final api = AdminApiClient(
      baseUrl: 'https://example.test/api/v1',
      client: MockClient((request) async {
        expect(request.url.path, '/api/v1/admin/catalog/categories');
        final page = int.parse(request.url.queryParameters['page']!);
        pages.add(page);
        final start = (page - 1) * 100;
        return http.Response(
          jsonEncode({
            'data': {
              'items': List.generate(
                page == 1 ? 100 : 1,
                (i) => {
                  'id': 'category-${start + i}',
                  'name': 'Catégorie ${start + i}',
                  'slug': 'category-${start + i}',
                  'sortOrder': start + i,
                },
              ),
              'total': 101,
              'page': page,
              'hasMore': page == 1,
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    )..accessToken = 'test';
    final result = await api.fetchCategories();
    expect(pages, [1, 2]);
    expect(result.total, 101);
    expect(result.items.length, 101);
    expect(result.items.last.id, 'category-100');
  });

  test(
    'collects 275 records without omissions and retains query on every page',
    () async {
      final pages = <int>[];
      final api = AdminApiClient(
        baseUrl: 'https://example.test/api/v1',
        client: MockClient((request) async {
          final page = int.parse(request.url.queryParameters['page']!);
          pages.add(page);
          expect(request.url.queryParameters['search'], 'riz');
          final start = (page - 1) * 100;
          return http.Response(
            jsonEncode({
              'data': {
                'items': List.generate(
                  page == 3 ? 75 : 100,
                  (i) => {'id': 'order-${start + i}', 'items': []},
                ),
                'total': 275,
                'page': page,
                'limit': 100,
                'hasMore': page < 3,
              },
            }),
            200,
          );
        }),
      )..accessToken = 'test';
      final result = await api.fetchOrders(search: 'riz');
      expect(pages, [1, 2, 3]);
      expect(result.items.length, 275);
      expect(result.items.map((e) => e.id).toSet().length, 275);
      expect(result.total, 275);
      expect(result.hasMore, false);
    },
  );

  for (final scenario in [
    'duplicate',
    'empty',
    'changedTotal',
    'prematureEnd',
  ]) {
    test('rejects incomplete collection: $scenario', () async {
      final api = AdminApiClient(
        baseUrl: 'https://example.test/api/v1',
        client: MockClient((request) async {
          final page = int.parse(request.url.queryParameters['page']!);
          return http.Response(
            jsonEncode({
              'data': {
                'items': page == 2 && scenario == 'empty'
                    ? []
                    : [
                        {'id': scenario == 'duplicate' ? 'same' : 'id-$page'},
                      ],
                'total': page == 2 && scenario == 'changedTotal' ? 4 : 3,
                'page': page,
                'hasMore': scenario == 'prematureEnd' ? false : true,
              },
            }),
            200,
          );
        }),
      )..accessToken = 'test';
      await expectLater(api.fetchOrders(), throwsA(isA<AdminApiException>()));
    });
  }
}

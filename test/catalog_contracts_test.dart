import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';

const kitchenA = '11111111-1111-4111-8111-111111111111';
const kitchenB = '22222222-2222-4222-8222-222222222222';
const productId = '33333333-3333-4333-8333-333333333333';
const kitchens = [
  AdminDashboardKitchen(id: kitchenA, name: 'A'),
  AdminDashboardKitchen(id: kitchenB, name: 'B'),
];
http.Response ok(dynamic data) =>
    http.Response(jsonEncode({'data': data}), 200);
AdminApiClient client(Future<http.Response> Function(http.Request) handler) =>
    AdminApiClient(
        baseUrl: 'https://api.example.test/api/v1',
        client: MockClient(handler),
      )
      ..accessToken = 'synthetic'
      ..kitchenScope.configure(kitchens, role: 'ADMIN')
      ..kitchenScope.select(kitchens.first.id);

void main() {
  test(
    'missing or malformed read versions are never guessed as version one',
    () {
      for (final version in [null, '1', 1.5, 0, -1]) {
        expect(
          AdminProductRecord.fromJson({'id': productId, 'version': version})
              .version,
          0,
        );
        expect(
          AdminRecipeRecord.fromJson({'id': productId, 'version': version})
              .version,
          0,
        );
      }
    },
  );

  test('product write mapping preserves the loaded version and strips Prisma variant ownership', () {
    final record = AdminProductRecord.fromJson({
      'id': productId,
      'kitchenId': kitchenA,
      'version': 7,
      'name': 'Repas',
      'categoryId': null,
      'allergens': ['arachide'],
      'tags': ['plat'],
      'modifierGroups': [],
      'variants': [
        {
          'id': kitchenB,
          'productId': productId,
          'name': 'Grande',
          'sku': 'LARGE',
          'priceMinor': 2200,
          'isDefault': true,
          'available': true,
        },
      ],
    });
    final body = record.toPayload(kitchenId: kitchenA);
    expect(body['expectedVersion'], 7);
    expect(body.containsKey('categoryId'), isTrue);
    expect(body['categoryId'], isNull);
    expect((body['variants'] as List).single, {
      'id': kitchenB,
      'name': 'Grande',
      'sku': 'LARGE',
      'priceMinor': 2200,
      'isDefault': true,
      'available': true,
    });
    expect(body['allergens'], ['arachide']);
    expect(record.variants.single['productId'], productId);
  });

  for (final path in [
    '/admin/catalog/products/$productId/preview',
    '/admin/support/tickets/$productId/account-review',
  ]) {
    test(
      'global POST allowed only for the declared operation: $path',
      () async {
        var calls = 0;
        final api = client((request) async {
          calls++;
          return ok({'accepted': true});
        });
        api.kitchenScope.select(null);
        expect(await api.post(path, authenticated: true, body: {}), {
          'accepted': true,
        });
        expect(calls, 1);
        for (final blocked in [
          '/admin/catalog/products',
          '$path/other',
          '/admin/recipes',
        ]) {
          await expectLater(
            api.post(blocked, authenticated: true, body: {}),
            throwsA(
              isA<AdminApiException>().having(
                (e) => e.code,
                'code',
                'SELECT_KITCHEN',
              ),
            ),
          );
        }
        expect(calls, 1);
      },
    );
    test(
      'global POST still discards responses after a kitchen change: $path',
      () async {
        final response = Completer<http.Response>();
        final api = client((_) => response.future)..kitchenScope.select(null);
        final pending = api.post(path, authenticated: true, body: {});
        final assertion = expectLater(
          pending,
          throwsA(
            isA<AdminApiException>().having(
              (e) => e.code,
              'code',
              'KITCHEN_CONTEXT_CHANGED',
            ),
          ),
        );
        await Future<void>.delayed(Duration.zero);
        api.kitchenScope.select(kitchenB);
        response.complete(ok({}));
        await assertion;
      },
    );
  }
  test('uncertain writes reject a new body, replay frozen bytes after refresh, and clear on logout', () async {
    final writes = <http.Request>[];
    var attempt = 0;
    final api = client((request) async {
      if (request.url.path.endsWith('/auth/refresh')) {
        return ok({'accessToken': 'fresh', 'refreshToken': 'rotated'});
      }
      if (request.url.path.endsWith('/auth/logout')) return ok({});
      writes.add(request);
      attempt++;
      if (attempt == 1) throw http.ClientException('lost after commit');
      if (attempt == 2) return http.Response('{}', 401);
      return ok({'id': productId, 'version': 1});
    })..refreshToken = 'synthetic-refresh';
    final body = <String, dynamic>{
      'kitchenId': kitchenA,
      'name': 'Original',
      'variants': <dynamic>[],
    };
    await expectLater(
      api.saveProduct(body: body),
      throwsA(isA<AdminApiException>()),
    );
    body['name'] = 'Must not be sent';
    await expectLater(
      api.saveProduct(body: body),
      throwsA(
        isA<AdminApiException>().having(
          (e) => e.code,
          'code',
          'CATALOG_WRITE_PENDING',
        ),
      ),
    );
    expect(writes, hasLength(1));
    await api.saveProduct(body: body, resume: true);
    expect(writes, hasLength(3));
    expect(writes.map((r) => r.body).toSet(), hasLength(1));
    expect(
      writes.map((r) => r.headers['idempotency-key']).toSet(),
      hasLength(1),
    );
    expect(writes.last.headers['authorization'], 'Bearer fresh');
    await expectLater(
      api.saveProduct(body: body, resume: true),
      throwsA(
        isA<AdminApiException>().having(
          (e) => e.code,
          'code',
          'CATALOG_REPLAY_MISSING',
        ),
      ),
    );
    expect(writes, hasLength(3));
    await api.logout();
    expect(api.pendingCatalogWrite('/admin/catalog/products'), isNull);
  });

  test('invalid success JSON leaves an unresolved write and logout cannot restore it', () async {
    var calls = 0;
    final api = client((request) async {
      calls++;
      return request.url.path.endsWith('/auth/logout')
          ? ok({})
          : http.Response('not JSON', 200);
    });
    await expectLater(
      api.saveCategory(body: {'name': 'Plats'}),
      throwsA(isA<AdminApiException>()),
    );
    expect(
      api.pendingCatalogWrite('/admin/catalog/categories')!.uncertain,
      isTrue,
    );
    await api.logout();
    expect(api.pendingCatalogWrite('/admin/catalog/categories'), isNull);
    expect(calls, 2);
  });

  for (final path in [
    '/admin/catalog/products/$productId/preview',
    '/admin/support/tickets/$productId/account-review',
  ]) {
    test(
      'POST exception still rejects late responses after logout: $path',
      () async {
        final response = Completer<http.Response>();
        final api = client(
          (request) => request.url.path.endsWith('/auth/logout')
              ? Future.value(ok({}))
              : response.future,
        );
        api.kitchenScope.select(null);
        final pending = api.post(path, authenticated: true, body: {});
        final assertion = expectLater(
          pending,
          throwsA(
            isA<AdminApiException>().having(
              (e) => e.code,
              'code',
              'UNAUTHENTICATED',
            ),
          ),
        );
        await Future<void>.delayed(Duration.zero);
        await api.logout();
        response.complete(ok({}));
        await assertion;
      },
    );
  }

  test('global account review is independent of active kitchens; kitchen writes remain blocked', () async {
    var calls = 0;
    final api = client((_) async {
      calls++;
      return ok({});
    });
    api.kitchenScope.configure([], role: 'ADMIN');
    await api.post(
      '/admin/support/tickets/$productId/account-review',
      authenticated: true,
      body: {},
    );
    await expectLater(
      api.post('/admin/catalog/products', authenticated: true, body: {}),
      throwsA(
        isA<AdminApiException>().having((e) => e.code, 'code', 'NO_KITCHEN'),
      ),
    );
    expect(calls, 1);
  });
}

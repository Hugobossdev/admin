import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/core/operations_api.dart';

void main() {
  test('the Flutter Admin client consumes the real NestJS contracts', () async {
    final base = Platform.environment['MIADOUNOU_ADMIN_LIVE_API'];
    expect(
      base,
      isNotNull,
      reason: 'Run backend/scripts/verify-flutter-admin.cjs against disposable fixtures.',
    );
    final api = AdminApiClient(baseUrl: base!)
      ..accessToken = Platform.environment['MIADOUNOU_ADMIN_LIVE_ACCESS']
      ..refreshToken = Platform.environment['MIADOUNOU_ADMIN_LIVE_REFRESH'];
    final user = await api.fetchCurrentUser();
    expect(user.role, 'ADMIN');
    await api.fetchCapabilities();
    expect(api.allows('iam.manage'), isTrue);
    final kitchens = await api.fetchAuthorizedKitchens();
    expect(kitchens.single.name, 'Cuisine test Flutter');
    api.kitchenScope.configure(kitchens, role: user.role);
    final products = await api.fetchProducts();
    expect(products.items.single.name, 'Article test Flutter');
    expect((await api.fetchDashboard()).orders, 0);
    for (final resources in operationResources.values) {
      for (final resource in resources) {
        final result = await api.fetchResource(resource);
        if (resource.path == '/admin/kitchens') {
          expect(result.items, hasLength(1));
        }
        if (resource.path == '/admin/staff') expect(result.items, hasLength(1));
      }
    }
    final analytics = await api.get('/admin/analytics', authenticated: true);
    expect(analytics['currency'], 'XOF');
    // Creates a real fixture through the same API used by the supplier form.
    await api.post(
      '/admin/suppliers',
      authenticated: true,
      body: {
        'name': 'Fournisseur test Flutter',
        'phone': '+22890000000',
        'active': true,
      },
      idempotencyKey: api.newMutationKey(),
    );
    final suppliers = await api.fetchResource(operationResources[6]![1]);
    expect(suppliers.items.single['name'], 'Fournisseur test Flutter');

    // L01: use actual server records, including Prisma variant ownership fields,
    // then verify persistence and optimistic conflicts through the Flutter client.
    final category = await api.saveCategory(
      body: {
        'name': 'Catégorie test L01',
        'slug': 'flutter-l01',
        'sortOrder': 0,
        'reason': 'Fixture de validation L01',
      },
    );
    expect(category.updatedAt, isNotNull);
    final renamed = await api.saveCategory(
      id: category.id,
      body: {
        'name': 'Catégorie relue L01',
        'slug': category.slug,
        'sortOrder': 1,
        'expectedUpdatedAt': category.updatedAt!.toUtc().toIso8601String(),
        'reason': 'Renommer la fixture L01',
      },
    );
    expect((await api.fetchCategories()).items.single.name, renamed.name);
    final original = products.items.single;
    final withVariant = await api.saveProduct(
      id: original.id,
      body: {
        ...original.toPayload(kitchenId: original.kitchenId),
        'categoryId': category.id,
        'variants': [
          {
            'name': 'Grande',
            'sku': 'FLUTTER-L01',
            'priceMinor': 3000,
            'isDefault': true,
            'available': true,
          },
        ],
        'reason': 'Variante de validation L01',
      },
    );
    expect(withVariant.version, original.version + 1);
    final loaded = (await api.fetchProducts()).items.single;
    expect(loaded.variants.single['productId'], original.id);
    final payload = {
      ...loaded.toPayload(kitchenId: loaded.kitchenId),
      'categoryId': null,
      'reason': 'Retirer la catégorie de la fixture L01',
    };
    final saved = await api.saveProduct(id: loaded.id, body: payload);
    final persisted = (await api.fetchProducts()).items.single;
    expect(persisted.categoryId, isNull);
    expect(persisted.version, loaded.version + 1);
    expect(persisted.variants.single['id'], loaded.variants.single['id']);
    await expectLater(
      api.saveProduct(id: loaded.id, body: payload),
      throwsA(
        isA<AdminApiException>().having((e) => e.statusCode, 'status', 409),
      ),
    );
    api.kitchenScope.select(null);
    final preview = await api.post(
      '/admin/catalog/products/${saved.id}/preview',
      authenticated: true,
      body: {
        'expectedVersion': saved.version,
        'quantity': 1,
        'variantId': saved.variants.single['id'],
        'modifiers': [],
      },
    );
    expect(preview, isA<Map<String, dynamic>>());
    expect(preview['priceOnly'], isTrue);
    expect(preview['productVersion'], saved.version);
    expect(preview['lineTotal'], 3000);
    await api.logout();
    expect(api.accessToken, isNull);
    expect(api.permissions, isNull);
  }, timeout: const Timeout(Duration(minutes: 3)));
}

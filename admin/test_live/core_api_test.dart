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
    await api.logout();
    expect(api.accessToken, isNull);
    expect(api.permissions, isNull);
  }, timeout: const Timeout(Duration(minutes: 3)));
}

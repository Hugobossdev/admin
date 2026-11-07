import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/admin_api.dart';

void main() {
  test('L07 actual Flutter client reads inactive kitchens and replays a versioned update', () async {
    final env = Platform.environment,
        api = AdminApiClient(baseUrl: Platform.environment['L07_API_URL']!)
          ..accessToken = Platform.environment['L07_ADMIN_ACCESS'];
    final user = await api.fetchCurrentUser();
    await api.fetchCapabilities();
    api.kitchenScope.configure(
      await api.fetchAuthorizedKitchens(),
      role: user.role,
      staffKitchenId: user.kitchenId,
    );
    final id = env['L07_KITCHEN_ID']!, path = '/admin/kitchens/$id';
    final row = Map<String, dynamic>.from(
      await api.get(path, authenticated: true) as Map,
    );
    expect(row['active'], false);
    expect(api.kitchenScope.kitchens.any((k) => k.id == id && !k.active), true);
    final body = {
      for (final key in [
        'name',
        'address',
        'capacity',
        'latitude',
        'longitude',
        'schedules',
        'active',
      ])
        key: row[key],
      'expectedVersion': row['version'],
      'reason': 'Vérification client Dart réel',
    };
    final key = api.newMutationKey();
    final first = await api.request(
      'PUT',
      path,
      body: body,
      authenticated: true,
      idempotencyKey: key,
    );
    final second = await api.request(
      'PUT',
      path,
      body: body,
      authenticated: true,
      idempotencyKey: key,
    );
    expect(first['version'], second['version']);
    expect(first['version'], (row['version'] as int) + 1);
    final zones = await api.get(
      '$path/zones?limit=1&page=1',
      authenticated: true,
    );
    expect(zones['hasMore'], true);
    final stock = await api.get(
      '$path/resources?kind=inventory',
      authenticated: true,
    );
    expect(stock['items'], isNotEmpty);
  });
}

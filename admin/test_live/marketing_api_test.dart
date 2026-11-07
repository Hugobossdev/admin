import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/core/operations_api.dart';

void main() {
  test('L09 real API lists and reads executed campaign', () async {
    final api = AdminApiClient(baseUrl: Platform.environment['L09_API_URL']!)
      ..accessToken = Platform.environment['L09_ADMIN_ACCESS']!
      ..permissions = {'marketing.read', 'marketing.write'};
    final list = await api.fetchResource(operationResources[11]![1]);
    expect(list.items, isNotEmpty);
    final id = Platform.environment['L09_CAMPAIGN_ID']!;
    final data =
        await api.get('/admin/campaigns/$id', authenticated: true) as Map;
    expect(data['status'], 'COMPLETED');
    expect((data['deliveries'] as Map)['SENT'], 1);
  }, skip: Platform.environment['L09_API_URL'] == null);
}

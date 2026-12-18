import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/admin_api.dart';

void main() {
  test('L11 Admin reads the accepted Cake, historical cost and blocked privacy plan', () async {
    final e = Platform.environment;
    final api = AdminApiClient(baseUrl: e['L11_API_URL']!)
      ..accessToken = e['L11_ADMIN_ACCESS']!
      ..permissions = {'cake.read', 'reports.read', 'privacy.prepare'};
    final cake = await api.get(
      '/admin/cake-quotes/${e['L11_CAKE_ID']}',
      authenticated: true,
    );
    expect(cake['status'], 'ACCEPTED');
    expect(cake['orderId'], e['L11_ORDER_ID']);
    final report = await api.get(
      '/admin/reports?range=today&kitchenId=${e['L11_KITCHEN_ID']}',
      authenticated: true,
    );
    final metrics = {for (final m in report['metrics']) m['key']: m['value']};
    expect(metrics['knownMaterialCost'], 12);
    expect(metrics['costCoveredOrders'], 1);
    expect(metrics['productionCost'], isNull);
    final plan = await api.get(
      '/admin/support/tickets/${e['L11_PRIVACY_ID']}/privacy-preparation',
      authenticated: true,
    );
    expect(plan['verified'], true);
    expect(plan['executionAvailable'], true);
    expect(plan['deletionScheduledAt'], isNotNull);
    expect(plan['effectiveDeletion'], false);
  }, skip: Platform.environment['L11_API_URL'] == null);
}

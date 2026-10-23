import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/admin_api.dart';

void main() {
  test('Admin reads the same completed paid delivered order', () async {
    final env = Platform.environment;
    expect(
      env['MIADOUNOU_LIVE_API'],
      isNotNull,
      reason: 'Run backend npm run test:flutter-order with isolated fixtures.',
    );
    final api = AdminApiClient(baseUrl: env['MIADOUNOU_LIVE_API']!)
      ..accessToken = env['MIADOUNOU_LIVE_ACCESS'];
    final detail = await api.fetchOrderDetail(env['MIADOUNOU_LIVE_ORDER']!);
    expect(detail.order.id, env['MIADOUNOU_LIVE_ORDER']);
    expect(detail.order.status, 'COMPLETED');
    expect(detail.order.paymentStatus, 'SUCCEEDED');
    expect(detail.deliveryStatus, 'DELIVERED');
    expect(detail.order.total, int.parse(env['MIADOUNOU_LIVE_TOTAL']!));
    expect(detail.order.orderedItems, isNotEmpty);
    expect(
      (await api.fetchOrders()).items.where((row) => row.id == detail.order.id),
      hasLength(1),
    );
  }, timeout: const Timeout(Duration(minutes: 2)));
}

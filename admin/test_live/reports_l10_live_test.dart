import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/admin_api.dart';

void main() {
  test('L10 real Core API reports, bounded export, order and catalogue histories', () async {
    final env = Platform.environment;
    final api = AdminApiClient(baseUrl: env['L10_API_URL']!)
      ..accessToken = env['L10_ACCESS']!
      ..permissions = {
        'reports.read',
        'reports.export',
        'orders.read',
        'catalog.read',
      };
    final report = await api.get(
      '/admin/reports?from=2026-10-20T00:00:00Z&to=2026-10-21T23:59:59.999Z&kitchenId=${env['L10_KITCHEN_ID']}',
      authenticated: true,
    ) as Map;
    expect(
      (report['metrics'] as List).firstWhere(
        (m) => m['key'] == 'orders',
      )['value'],
      4,
    );
    final exported = await api.post(
      '/admin/reports/export',
      authenticated: true,
      body: {
        'from': report['period']['from'],
        'to': report['period']['to'],
        'kitchenId': env['L10_KITCHEN_ID'],
        'dataset': 'summary',
        'format': 'csv',
        'reason': 'Client Dart synthétique',
      },
    );
    expect(
      utf8.decode(base64Decode(exported['contentBase64'] as String)),
      contains('Période précédente'),
    );
    final history = await api.get(
      '/admin/orders/${env['L10_ORDER_ID']}/history?section=events&page=6&limit=20',
      authenticated: true,
    ) as Map;
    expect(history['total'], 107);
    expect((history['items'] as List).length, 7);
    final revisions = await api.get(
      '/admin/catalog/products/${env['L10_PRODUCT_ID']}/history?page=2&limit=2',
      authenticated: true,
    ) as Map;
    expect((revisions['items'] as List).map((r) => r['version']).toList(), [
      2,
      1,
    ]);
  }, skip: Platform.environment['L10_API_URL'] == null);
}

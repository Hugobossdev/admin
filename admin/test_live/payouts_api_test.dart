import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/admin_api.dart';

void main() {
  test('L06 Admin reads, rejects with version and observes released reservation', () async {
    final api = AdminApiClient(baseUrl: Platform.environment['L06_API_URL']!)
      ..accessToken = Platform.environment['L06_ADMIN_ACCESS'];
    await api.fetchCapabilities();
    expect(api.allows('finance.payout'), isTrue);
    final id = Platform.environment['L06_PAYOUT_ID']!;
    final detail = await api.get(
      '/admin/payouts/$id?limit=10&offset=0',
      authenticated: true,
    );
    expect(detail['payout']['status'], 'REQUESTED');
    expect(detail['balance']['reserved'], 400);
    await api.saveRecoverable('POST', '/admin/payouts/$id/reject', {
      'expectedVersion': detail['payout']['version'],
      'reason': 'Synthetic Dart verification',
    });
    final after = await api.get(
      '/admin/payouts/$id?limit=10&offset=0',
      authenticated: true,
    );
    expect(after['payout']['status'], 'REJECTED');
    expect(after['balance']['reserved'], 0);
    final export = await api.get(
      '/admin/payouts/export?driverId=${detail['payout']['driverId']}&limit=25&offset=0',
      authenticated: true,
    );
    expect(export['csv'], contains(id));
  }, skip: Platform.environment['L06_API_URL'] == null);
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/core/operations_api.dart';

// Exercise the actual sibling Dely HTTP client without adding an app dependency.
// ignore: avoid_relative_lib_imports
import '../../dely/lib/core/dely_api.dart';

void main() {
  test('Real Admin durable offer, Dely acceptance and pickup share Core state', () async {
    final env = Platform.environment;
    final api = AdminApiClient(baseUrl: env['MIADOUNOU_ADMIN_LIVE_API']!)
      ..accessToken = env['MIADOUNOU_ADMIN_LIVE_ACCESS']
      ..refreshToken = env['MIADOUNOU_ADMIN_LIVE_REFRESH'];
    final user = await api.fetchCurrentUser();
    await api.fetchCapabilities();
    api.kitchenScope.configure(
      await api.fetchAuthorizedKitchens(),
      role: user.role,
      staffKitchenId: user.kitchenId,
    );
    final dely = DelyApi(baseUrl: env['MIADOUNOU_ADMIN_LIVE_API']!)
      ..accessToken = env['MIADOUNOU_DELY_LIVE_ACCESS']
      ..refreshToken = env['MIADOUNOU_DELY_LIVE_REFRESH'];
    final id = env['MIADOUNOU_DISPATCH_JOB']!;
    await api.mutations.run('dispatch.offer', id, {
      'driverId': env['MIADOUNOU_DISPATCH_DRIVER'],
      'expiresInSeconds': 60,
    });
    final offers = await api.dispatchOffers(id);
    expect(offers.single['status'], 'PENDING');
    await dely.answerOffer(offers.single['id'], accept: true);
    await dely.transition(id, 'arrive-pickup');
    var detail = await api.dispatchDetail(id);
    expect(detail['pickup']['eligible'], true);
    final proof = await api.pickupCode(detail['delivery']['orderId']);
    await dely.transition(id, 'confirm-pickup', code: proof['code']);
    detail = await api.dispatchDetail(id);
    expect(detail['delivery']['status'], 'PICKED_UP');
    expect(detail['pickup']['eligible'], false);
    await expectLater(
      dely.transition(id, 'confirm-pickup', code: proof['code']),
      throwsA(isA<DelyApiException>()),
    );
  });
}

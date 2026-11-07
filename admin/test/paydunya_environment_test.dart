import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/admin_api.dart';

void main() {
  test(
    'confirmed PayDunya sandbox remains labelled as test money in Admin',
    () {
      final payment = AdminPaymentRecord.fromJson({
        'id': 'isolated',
        'orderId': 'isolated-order',
        'amount': 200,
        'currency': 'XOF',
        'status': 'SUCCEEDED',
        'provider': 'paydunya',
        'providerPayload': {'mode': 'test'},
      });
      expect(payment.provider, 'paydunya');
      expect(payment.providerLabel, contains('aucun débit réel'));
      expect(payment.isSandbox, isTrue);
      expect(payment.status, 'SUCCEEDED');
    },
  );

  test('absent or live metadata never invents sandbox provenance', () {
    for (final payload in [
      null,
      <String, dynamic>{},
      {'mode': 'live'},
      {'mode': 'unknown'},
    ]) {
      final payment = AdminPaymentRecord.fromJson({
        'provider': 'paydunya',
        'providerPayload': payload,
      });
      expect(payment.isSandbox, isFalse);
      expect(payment.providerLabel, 'paydunya');
    }
  });
}

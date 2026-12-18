import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/orders/management/order_receipt.dart';
import 'package:miadounou_admin/features/orders/management/order_vocabulary.dart';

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

  test('SasPay sandbox payment is labelled as test money in Admin', () {
    final payment = AdminPaymentRecord.fromJson({
      'provider': 'saspay',
      'providerPayload': {'mode': 'test'},
    });
    expect(payment.isSandbox, isTrue);
    expect(payment.providerLabel, contains('aucun débit réel'));
    final live = AdminPaymentRecord.fromJson({
      'provider': 'saspay',
      'providerPayload': {'mode': 'live'},
    });
    expect(live.isSandbox, isFalse);
  });

  test(
    'sandbox SasPay order shows the test mark in list, sheet, receipt and KDS',
    () {
      const order = {
        'id': 'order-sandbox-1',
        'paymentMethod': 'saspay',
        'paymentChannel': 'orange-money-ci',
        'paymentEnvironment': 'test',
      };
      final record = AdminOrderRecord.fromJson(order);
      expect(record.isSandbox, isTrue);
      expect(
        paymentMethodLabel(
          record.paymentMethod,
          channel: record.paymentChannel,
          sandbox: record.isSandbox,
        ),
        'Orange Money · SasPay (test)',
      );
      expect(paymentMethodLabel('saspay', channel: 'wave-ci'), 'Wave · SasPay');
      expect(
        AdminOrderRecord.fromJson({'id': 'o', 'paymentMethod': 'saspay'})
            .isSandbox,
        isFalse,
      );
      final detail = AdminOrderDetail.fromJson({...order, 'payments': []});
      expect(
        orderReceiptHtml(detail),
        contains('Orange Money · SasPay (test)'),
      );
      final ticket = AdminKdsTicket.fromJson({'id': 't', 'order': order});
      expect(ticket.isSandbox, isTrue);
    },
  );
}

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/orders/management/order_detail_view.dart';
import 'package:miadounou_admin/features/orders/management/order_vocabulary.dart';
import 'package:miadounou_admin/features/shell/operation_form.dart';
import 'package:miadounou_admin/main.dart';

const orderId = '0b6f4e7a-1111-4111-8111-111111111111';

Map<String, dynamic> _order() => {
  'id': orderId,
  'kitchenId': 'a',
  'version': 3,
  'items': [],
  'status': 'CONFIRMED',
  'paymentStatus': 'SUCCEEDED',
  'productionStatus': 'NOT_STARTED',
  'deliveryStatus': 'UNASSIGNED',
  'operationalStatus': 'pending_confirmation',
  'paymentMethod': 'saspay',
  'subtotal': 3000,
  'total': 3000,
  'createdAt': '2026-11-09T10:00:00.000Z',
  'customer': {'displayName': 'Client Test'},
  'payments': [],
  'refunds': [],
  'events': [],
  'actions': [
    {'action': 'accept', 'allowed': true},
  ],
};

AdminApiClient _api(Future<http.Response> Function(http.Request) handler) =>
    AdminApiClient(
        baseUrl: 'https://api.example.test/api/v1',
        client: MockClient(handler),
      )
      ..accessToken = 'test'
      ..permissions = {'orders.read', 'orders.accept'}
      ..kitchenScope.configure(const [
        AdminDashboardKitchen(id: 'a', name: 'A'),
        AdminDashboardKitchen(id: 'b', name: 'B'),
      ], role: 'ADMIN');

void main() {
  test('a free order has nothing to pay nor to refund', () {
    expect(paymentMethodLabel('free'), 'Offert');
    expect(paymentStatusLabel('SUCCEEDED', method: 'free'), 'Rien à payer');
    expect(
      paymentStatusLabel('REFUNDED', method: 'free'),
      'Annulée, rien à rembourser',
    );
  });

  test('an English server refusal reaches the operator in French', () async {
    Future<String> refusal(String message) async {
      final api = _api(
        (_) async => http.Response(
          jsonEncode({
            'error': {'code': 'CONFLICT', 'message': message},
          }),
          409,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      );
      try {
        await api.fetchOrderDetail(orderId);
      } on AdminApiException catch (e) {
        return e.message;
      }
      fail('refusal expected');
    }

    expect(
      await refusal('Driver already has an active delivery.'),
      'Ce livreur a déjà une livraison en cours.',
    );
    expect(await refusal('Commande déjà terminée.'), 'Commande déjà terminée.');
  });

  test('reconciliation issues and providers are named in French', () {
    expect(
      reconciliationIssueLabel('AMOUNT_MISMATCH'),
      'Montant payé différent du total de la commande',
    );
    expect(
      reconciliationIssueLabel('REFUND_LEDGER_MISMATCH:refund-1'),
      startsWith('Écriture de remboursement'),
    );
    expect(
      timelineLabels['payment.refund_manual_required'],
      'Remboursement à exécuter à la main',
    );
  });

  test('a coupon date without time stays valid until the end of that day', () {
    expect(
      DateTime.parse(operationDateIso('expiresAt', '2026-12-31')).toLocal(),
      DateTime(2026, 12, 31, 23, 59, 59, 999),
    );
    expect(
      DateTime.parse(operationDateIso('startsAt', '2026-12-31')).toLocal(),
      DateTime(2026, 12, 31),
    );
    expect(
      DateTime.parse(operationDateIso('expiresAt', '2026-12-31T10:00:00'))
          .toLocal(),
      DateTime(2026, 12, 31, 10),
    );
  });

  testWidgets('global view shows an order without its actions, and says why', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _api(
      (request) async => http.Response(
        jsonEncode({'data': _order()}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      ),
    );
    Future<void> open(String key) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: adminTheme(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: OrderDetailView(
                key: ValueKey(key),
                api: api,
                orderId: orderId,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await open('global');
    expect(find.textContaining('Vue globale'), findsOneWidget);
    expect(find.text('Confirmer'), findsNothing);
    api.kitchenScope.select('a');
    await open('kitchen');
    expect(find.textContaining('Vue globale'), findsNothing);
    expect(find.text('Confirmer'), findsOneWidget);
  });
}

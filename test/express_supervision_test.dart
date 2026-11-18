import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/express/express_supervision_page.dart';
import 'package:miadounou_admin/features/shell/operation_actions.dart';

http.Response ok(dynamic data) => http.Response(
  jsonEncode({'data': data}),
  200,
  headers: {'content-type': 'application/json'},
);

AdminApiClient client(
  Future<http.Response> Function(http.Request) handler,
  Set<String> permissions,
) =>
    AdminApiClient(
        baseUrl: 'http://localhost/api/v1',
        client: MockClient(handler),
      )
      ..accessToken = 'synthetic'
      ..permissions = permissions;

void main() {
  testWidgets(
    'supervision shows server indicators and relaunches a failed email',
    (tester) async {
      final requests = <http.Request>[];
      final api = client((request) async {
        requests.add(request);
        final path = request.url.path;
        if (path.endsWith('/admin/express/overview')) {
          return ok({
            'period': {'label': 'Aujourd’hui'},
            'today': 7,
            'total': 7,
            'inDelivery': 2,
            'incidents': 1,
            'counts': {'preparing': 3, 'delivered': 2, 'delivery_failed': 1},
          });
        }
        if (path.endsWith('/admin/express/notifications')) {
          return ok({
            'items': [
              {
                'id': 'e1',
                'status': 'FAILED',
                'attemptCount': 4,
                'lastError': 'http_500',
                'notification': {'title': 'Commande livrée', 'orderId': 'o1'},
              },
            ],
            'failures': {'push': 0, 'email': 1},
          });
        }
        if (path.endsWith('/admin/express/notification-templates')) {
          return ok({
            'items': [
              {
                'event': 'ORDER_CONFIRMED',
                'title': 'Commande acceptée',
                'body': 'Votre commande a été acceptée.',
                'audience': 'customer',
                'email': true,
              },
            ],
          });
        }
        if (path.endsWith('/retry')) return ok({'status': 'QUEUED'});
        return http.Response('{}', 404);
      }, {'orders.read', 'system.read', 'system.write'});
      tester.view.physicalSize = const Size(1400, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ExpressSupervisionPage(api: api)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Commandes du jour'), findsOneWidget);
      expect(find.text('7'), findsWidgets);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('express-count-preparing')),
          matching: find.text('3'),
        ),
        findsOneWidget,
      );
      expect(find.text('Commande acceptée · client'), findsOneWidget);
      expect(find.textContaining('http_500'), findsOneWidget);
      await tester.tap(find.text('Email'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Relancer'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Brevo rétabli');
      await tester.tap(find.widgetWithText(FilledButton, 'Relancer'));
      await tester.pumpAndSettle();
      final retry = requests.where(
        (r) =>
            r.url.path.endsWith('/admin/express/notifications/email/e1/retry'),
      );
      expect(retry, hasLength(1));
      expect(jsonDecode(retry.single.body), {'reason': 'Brevo rétabli'});
    },
  );

  testWidgets('without system permissions only the indicators are shown', (
    tester,
  ) async {
    final paths = <String>[];
    final api = client((request) async {
      paths.add(request.url.path);
      return ok({
        'today': 0,
        'total': 0,
        'inDelivery': 0,
        'incidents': 0,
        'counts': {},
      });
    }, {'orders.read'});
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ExpressSupervisionPage(api: api)),
      ),
    );
    await tester.pumpAndSettle();
    expect(paths.every((p) => p.endsWith('/admin/express/overview')), isTrue);
    expect(find.text('Journaux d’envoi des notifications'), findsNothing);
  });

  test('dispatch offers the failure declaration only after pickup', () {
    for (final status in ['PICKED_UP', 'TO_DROPOFF', 'ARRIVED']) {
      final actions = operationsFor('/admin/dispatch/jobs', {
        'id': 'job',
        'status': status,
      }, 'STAFF');
      expect(actions.single.path, '/admin/dispatch/jobs/job/fail');
      expect(actions.single.permission, 'dispatch.write');
    }
    for (final status in ['ASSIGNED', 'AT_PICKUP', 'DELIVERED', 'FAILED']) {
      final actions = operationsFor('/admin/dispatch/jobs', {
        'id': 'job',
        'status': status,
      }, 'STAFF');
      expect(
        actions.any((a) => a.path.endsWith('/fail')),
        isFalse,
        reason: status,
      );
    }
  });

  testWidgets(
    'finance records a cash remittance and support reactivates cash on delivery',
    (tester) async {
      final posts = <http.Request>[];
      final api = client(
        (request) async {
          final path = request.url.path;
          if (request.method == 'POST') {
            posts.add(request);
            return ok({'ok': true});
          }
          if (path.endsWith('/overview'))
            return ok({
              'today': 0,
              'total': 0,
              'inDelivery': 0,
              'incidents': 0,
              'counts': {},
            });
          if (path.endsWith('/cash-positions'))
            return ok({
              'items': [
                {'driverId': 'd1', 'fullName': 'Awa Konan', 'cashOwed': 4300},
              ],
            });
          if (path.endsWith('/cash-suspensions'))
            return ok({
              'items': [
                {
                  'customerId': 'c1',
                  'fullName': 'Client Test',
                  'suspendedAt': '2026-11-09T09:00:00Z',
                },
              ],
            });
          return http.Response('{}', 404);
        },
        {
          'orders.read',
          'finance.read',
          'finance.payout',
          'customers.read',
          'customers.restrict',
        },
      );
      tester.view.physicalSize = const Size(1400, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ExpressSupervisionPage(api: api)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('4300 XOF dus'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('remit-d1')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '3000');
      await tester.tap(find.text('Continuer'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'RC-0001');
      await tester.tap(find.text('Continuer'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Billets comptés');
      await tester.tap(find.text('Continuer'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('reactivate-c1')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Client joint');
      await tester.tap(find.text('Continuer'));
      await tester.pumpAndSettle();
      expect(posts.map((r) => r.url.path.split('/api/v1').last), [
        '/admin/express/drivers/d1/cash-remittances',
        '/admin/express/customers/c1/cash-on-delivery/reactivate',
      ]);
      expect(jsonDecode(posts.first.body), {
        'amount': 3000,
        'receipt': 'RC-0001',
        'note': 'Billets comptés',
      });
      expect(jsonDecode(posts.last.body), {'reason': 'Client joint'});
    },
  );
}

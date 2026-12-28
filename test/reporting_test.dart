import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/main.dart';

import 'support/report_fixture.dart';

http.Response ok(dynamic value) => http.Response(
  jsonEncode({'data': value}),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
AdminApiClient client(Future<http.Response> Function(http.Request) handler) =>
    AdminApiClient(
      baseUrl: 'https://api.example.test/api/v1',
      client: MockClient(handler),
    )..accessToken = 'test';

void main() {
  test('maps reporting metadata and negative financial net', () async {
    final api = client(
      (request) async =>
          ok({...reportFixture(request.url), 'netCollected': -5000}),
    );
    final summary = await api.fetchFinance(range: '7d');
    expect(summary.period?.timeZone, 'Africa/Lagos');
    expect(summary.generatedAt, DateTime.utc(2026, 10, 15, 12, 0, 1));
    expect(summary.netCollected, -5000);
  });

  for (final range in ['7d', '90d']) {
    test(
      '$range is resolved again by the server on retry, refresh and controller recreation',
      () async {
        final requests = <Uri>[];
        var fail = true;
        final api = client((request) async {
          requests.add(request.url);
          if (request.url.path.endsWith('/finance')) {
            return ok(reportFixture(request.url));
          }
          if (request.url.path.endsWith('/payments') && fail) {
            fail = false;
            return http.Response('{}', 503);
          }
          return ok({'items': [], 'total': 0});
        });
        final controller = AdminFinanceController(api);
        await controller.selectPeriod(range);
        expect(controller.error, isNotNull);
        final from = controller.retainedFrom;
        final to = controller.retainedTo;
        expect(from, isNotNull);
        // The lists always use the bounds of the summary they are shown with.
        expect(requests.first.queryParameters['range'], range);
        await controller.load();
        expect(controller.error, isNull);
        expect(controller.selection.preset, range);
        expect(requests.last.queryParameters['from'], from);
        expect(requests.last.queryParameters['to'], to);
        controller.dispose();
        final returned = AdminFinanceController(api);
        await returned.load();
        expect(returned.error, isNull);
        expect(returned.selection.preset, range);
        expect(returned.retainedFrom, from);
        expect(returned.retainedTo, to);
        final summaryRequest = requests.lastWhere(
          (uri) => uri.path.endsWith('/finance'),
        );
        // A preset kept as fixed bounds would hide every later payment.
        expect(summaryRequest.queryParameters['range'], range);
        expect(summaryRequest.queryParameters.containsKey('to'), false);
        returned.dispose();
      },
    );
  }

  test('chosen dates stay fixed until another period is chosen', () async {
    final summaries = <Map<String, String>>[];
    final api = client((request) async {
      if (request.url.path.endsWith('/finance')) {
        summaries.add(request.url.queryParameters);
        return ok(reportFixture(request.url));
      }
      return ok({'items': [], 'total': 0});
    });
    final controller = AdminFinanceController(api);
    const from = '2026-10-01T00:00:00.000Z', to = '2026-10-03T23:59:59.999Z';
    await controller.load(from: from, to: to);
    await controller.load();
    expect(summaries.last['from'], from);
    expect(summaries.last['to'], to);
    expect(summaries.last.containsKey('range'), isFalse);
    for (final preset in ['yesterday', 'month']) {
      await controller.selectPeriod(preset);
      expect(summaries.last['range'], preset);
    }
    controller.dispose();
  });

  test('late period response cannot overwrite newer choice', () async {
    final delayed = Completer<http.Response>();
    Uri? oldRequest;
    final api = client((request) async {
      if (request.url.path.endsWith('/finance')) {
        if (request.url.queryParameters['range'] == '7d') {
          oldRequest = request.url;
          return delayed.future;
        }
        return ok(reportFixture(request.url));
      }
      return ok({'items': [], 'total': 0});
    });
    final controller = AdminFinanceController(api);
    final old = controller.selectPeriod('7d');
    await Future<void>.delayed(Duration.zero);
    await controller.selectPeriod('90d');
    final accepted = controller.retainedFrom;
    delayed.complete(ok(reportFixture(oldRequest!)));
    await old;
    expect(controller.selection.preset, '90d');
    expect(controller.retainedFrom, accepted);
    expect(controller.error, isNull);
    controller.dispose();
  });

  test('missing server dates fail explicitly without invented period or list reads', () async {
    var requests = 0;
    final api = client((_) async {
      requests++;
      return ok({});
    });
    final controller = AdminFinanceController(api);
    await controller.load();
    expect(controller.summary, isNull);
    expect(controller.error, contains('période du rapport manque'));
    expect(controller.retainedFrom, isNull);
    expect(requests, 1);
    controller.dispose();
  });

  test('logout clears remembered report periods', () async {
    final api = client(
      (request) async => ok(
        request.url.path.endsWith('/finance') ? reportFixture(request.url) : {},
      ),
    );
    final controller = AdminFinanceController(api);
    // A failed list response is enough to resolve and remember the report bounds.
    await controller.selectPeriod('90d');
    expect(api.financePeriod.resolved, isNotNull);
    controller.dispose();
    await api.logout();
    expect(api.financePeriod.preset, '30d');
    expect(api.financePeriod.resolved, isNull);
    expect(api.dashboardPeriod.preset, 'today');
  });

  testWidgets('live dashboard has no invented chart when API data is missing', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DashboardPage(store: AdminStore(), goTo: (_) {}),
        ),
      ),
    );
    expect(find.text('Performance de la semaine'), findsNothing);
    expect(find.text('Données du Core API indisponibles.'), findsOneWidget);
  });

  testWidgets(
    'dashboard refresh updates period/sync and keeps last verified snapshot on failure',
    (tester) async {
      addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final requests = <Uri>[];
      var fail = false;
      var revision = 0;
      final api = client((request) async {
        requests.add(request.url);
        if (request.url.path.endsWith('/dashboard')) {
          if (fail) return http.Response('{}', 503);
          revision++;
          return ok({
            ...reportFixture(request.url),
            'orders': 10 + revision,
            'generatedAt': '2026-10-15T12:00:0$revision.000Z',
          });
        }
        return ok({'items': [], 'total': 0});
      });
      api.kitchenScope.configure([
        const AdminDashboardKitchen(
          id: '11111111-1111-4111-8111-111111111111',
          name: 'Cuisine',
        ),
      ], role: 'ADMIN');
      await tester.pumpWidget(
        MaterialApp(
          home: AdminShell(
            store: AdminStore(),
            api: api,
            user: const AdminUser(
              displayName: 'Admin',
              email: '',
              role: 'ADMIN',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('2026-10-15 12:00:01 UTC'), findsOneWidget);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Actualiser'));
      await tester.pumpAndSettle();
      expect(find.textContaining('2026-10-15 12:00:02 UTC'), findsOneWidget);
      fail = true;
      await tester.tap(find.widgetWithText(OutlinedButton, 'Actualiser'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Données non actualisées'), findsOneWidget);
      expect(find.textContaining('2026-10-15 12:00:02 UTC'), findsOneWidget);
      expect(requests.last.queryParameters['range'], 'today');
      expect(
        requests.last.queryParameters['kitchenId'],
        api.kitchenScope.selectedId,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'finance displays meaningful amounts and retains dropdown after leaving module',
    (tester) async {
      addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
      final requests = <Uri>[];
      final api = client((request) async {
        requests.add(request.url);
        if (request.url.path.endsWith('/finance')) {
          return ok({
            ...reportFixture(request.url),
            'grossCollected': 10000,
            'refunded': 2500,
            'netCollected': 7500,
          });
        }
        return ok({'items': [], 'total': 0});
      });
      Widget page() => MaterialApp(
        home: Scaffold(body: RemoteFinancePage(api: api)),
      );
      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      expect(find.text('Encaissements confirmés'), findsOneWidget);
      expect(find.text('CA brut'), findsNothing);
      await tester.tap(find.byType(DropdownButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('7 jours').last);
      await tester.pumpAndSettle();
      final from = api.financePeriod.from;
      expect(api.financePeriod.preset, '7d');
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<DropdownButton<String>>(find.byType(DropdownButton<String>))
            .value,
        '7d',
      );
      expect(
        requests
            .lastWhere((uri) => uri.path.endsWith('/finance'))
            .queryParameters['range'],
        '7d',
      );
      expect(api.financePeriod.from, from);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('finance lists the payment alerts to refund or check (PAY-02)', (
    tester,
  ) async {
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    final api = client((request) async {
      if (request.url.path.endsWith('/finance')) {
        return ok(reportFixture(request.url));
      }
      if (request.url.path.endsWith('/finance/payment-alerts')) {
        return ok({
          'items': [
            {
              'id': 'a7f0c1d2-0000-4000-8000-000000000001',
              'type': 'payment.orphan_paid',
              'orderId': 'a1b2c3d4-0000-4000-8000-000000000000',
              'paymentIntentId': 'b1b2c3d4-0000-4000-8000-000000000000',
              'amount': 2300,
              'environment': 'live',
              'createdAt': '2026-12-18T10:00:00.000Z',
            },
            {
              'id': 'a7f0c1d2-0000-4000-8000-000000000002',
              'type': 'payment.reconciliation_required',
              'orderId': 'c1b2c3d4-0000-4000-8000-000000000000',
              'paymentIntentId': 'd1b2c3d4-0000-4000-8000-000000000000',
              'amount': 4100,
              'createdAt': '2026-12-18T11:00:00.000Z',
            },
          ],
          'total': 2,
          'page': 1,
        });
      }
      return ok({'items': [], 'total': 0});
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: RemoteFinancePage(api: api)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Paiements à rembourser ou à vérifier'), findsOneWidget);
    expect(find.text('2 alerte(s) sur la période'), findsOneWidget);
    expect(
      find.textContaining('Paiement reçu après clôture : à rembourser'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Paiement non vérifié : à contrôler dans SasPay'),
      findsOneWidget,
    );
    expect(
      find.textContaining('tentative d1b2c3d4-0000-4000-8000-000000000000'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}

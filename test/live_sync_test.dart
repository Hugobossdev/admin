import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/core/live_sync.dart';
import 'package:miadounou_admin/features/shell/live_panels.dart';
import 'package:miadounou_admin/main.dart';

import 'support/report_fixture.dart';

http.Response ok(dynamic data) => http.Response(
  jsonEncode({'data': data}),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
AdminApiClient client(Future<http.Response> Function(http.Request) handler) =>
    AdminApiClient(
        baseUrl: 'https://api.example.test/api/v1',
        client: MockClient(handler),
      )
      ..accessToken = 'test'
      ..kitchenScope.configure(const [
        AdminDashboardKitchen(id: 'kitchen-a', name: 'A'),
        AdminDashboardKitchen(id: 'kitchen-b', name: 'B'),
      ], role: 'ADMIN')
      ..kitchenScope.select('kitchen-a');

void main() {
  testWidgets(
    'polling refreshes projections, suspends in background and stops at logout',
    (tester) async {
      var reads = 0, projectionChanges = 0;
      final api = client((r) async {
        if (r.url.path.endsWith('/dashboard')) {
          reads++;
          return ok({...reportFixture(r.url), 'orders': reads});
        }
        return ok({'count': 2});
      });
      final sync = AdminLiveSync(api, interval: const Duration(seconds: 1));
      sync.addListener(() {
        if (sync.syncedAt != null) projectionChanges++;
      });
      await sync.refresh();
      expect(sync.dashboard!.orders, 1);
      expect(sync.unread, 2);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(reads, 2);
      expect(projectionChanges, greaterThan(0));
      sync.setForeground(false);
      await tester.pump(const Duration(seconds: 20));
      expect(reads, 2);
      sync.setForeground(true);
      await tester.pumpAndSettle();
      expect(reads, 3);
      await api.logout();
      await tester.pump(const Duration(seconds: 20));
      expect(reads, 3);
      expect(sync.dashboard, isNull);
      sync.dispose();
    },
  );
  testWidgets(
    'polling backoff retains verified snapshot and preference really disables timer',
    (tester) async {
      var fail = false, reads = 0;
      final api = client((r) async {
        if (r.url.path.endsWith('/dashboard')) {
          reads++;
          if (fail) return http.Response('{}', 503);
          return ok({...reportFixture(r.url), 'orders': 7});
        }
        return ok({'count': 0});
      });
      final sync = AdminLiveSync(api, interval: const Duration(seconds: 1));
      await sync.refresh();
      fail = true;
      await sync.refresh();
      expect(sync.error, isNotNull);
      expect(sync.dashboard!.orders, 7);
      expect(sync.nextDelay, const Duration(seconds: 2));
      sync.setEnabled(false);
      await tester.pump(const Duration(seconds: 20));
      expect(reads, 2);
      fail = false;
      sync.setEnabled(true);
      await tester.pumpAndSettle();
      expect(reads, 3);
      expect(sync.error, isNull);
      sync.dispose();
    },
  );
  testWidgets(
    'scope changes discard an old response and concurrent refresh uses one flight',
    (tester) async {
      final first = Completer<http.Response>();
      var calls = 0;
      final api = client((r) async {
        if (r.url.path.endsWith('/dashboard')) {
          calls++;
          if (calls == 1) return first.future;
          return ok({...reportFixture(r.url), 'orders': 20});
        }
        return ok({'count': 0});
      });
      final sync = AdminLiveSync(api, interval: const Duration(seconds: 1));
      final pending = sync.refresh();
      expect(identical(pending, sync.refresh()), true);
      await tester.pump();
      api.kitchenScope.select('kitchen-b');
      first.complete(
        ok({
          'orders': 99,
          ...reportFixture(Uri.parse('https://api.example.test?range=today')),
        }),
      );
      await pending;
      await tester.pumpAndSettle();
      expect(sync.dashboard!.orders, 20);
      expect(calls, 2);
      sync.dispose();
    },
  );
  testWidgets(
    'notifications read and cursor paging use real endpoints with no invented alerts',
    (tester) async {
      final seen = <String>[];
      var changed = 0;
      var drivers = 0;
      final api = client((r) async {
        seen.add('${r.method} ${r.url.path}');
        if (r.method == 'PATCH') return ok({});
        return ok({
          'items': [
            {
              'id': 'notice-1',
              'title': 'Notification Core',
              'body': 'Contenu serveur',
              'isRead': false,
              'entityType': 'event',
            },
            {
              'id': 'notice-2',
              'title': 'Nouveau dossier livreur',
              'body': 'À examiner',
              'isRead': false,
              'entityType': 'event',
              'action': 'OPEN_DRIVERS',
            },
          ],
          'nextCursor': r.url.queryParameters['cursor'] == null
              ? 'notice-1'
              : null,
        });
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LiveNotificationsDialog(
              api: api,
              onOrder: (_) async {},
              onDrivers: () => drivers++,
              onChanged: () => changed++,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Notification Core'), findsOneWidget);
      expect(find.textContaining('gingembre'), findsNothing);
      await tester.tap(find.text('Notification Core'));
      await tester.pumpAndSettle();
      expect(changed, 1);
      expect(seen, contains('PATCH /api/v1/notifications/notice-1/read'));
      await tester.tap(find.text('Tout marquer comme lu'));
      await tester.pumpAndSettle();
      expect(seen, contains('PATCH /api/v1/notifications/read-all'));
      expect(drivers, 0);
      await tester.tap(find.text('Nouveau dossier livreur'));
      await tester.pumpAndSettle();
      expect(drivers, 1);
      expect(changed, 3);
      await tester.tap(find.text('Suivant'));
      await tester.pumpAndSettle();
      expect(find.text('Contenu serveur'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'real shell connects dispatch without demo data and uses scoped server search',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final requests = <Uri>[];
      final store = AdminStore();
      final api = client((r) async {
        requests.add(r.url);
        if (r.url.path.endsWith('/dashboard')) return ok(reportFixture(r.url));
        if (r.url.path.endsWith('/unread-count')) return ok({'count': 0});
        if (r.url.path.endsWith('/dispatch/jobs')) {
          return ok([
            {
              'id': 'mission-real',
              'orderId': 'Commande serveur',
              'status': 'UNASSIGNED',
              'fee': 500,
            },
          ]);
        }
        return ok({'items': [], 'total': 0, 'nextCursor': null});
      });
      api.permissions = {'dispatch.read', 'dashboard.read', 'orders.read'};
      await tester.pumpWidget(
        MaterialApp(
          home: AdminShell(
            api: api,
            store: store,
            user: const AdminUser(
              displayName: 'Admin',
              email: '',
              role: 'ADMIN',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dispatch').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('Commande serveur'), findsOneWidget);
      expect(find.textContaining('Non raccordé :'), findsNothing);
      await tester.enterText(find.byType(TextField).first, 'Client réel');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('#MD-2048'), findsNothing);
      expect(
        requests.any(
          (u) =>
              u.path.endsWith('/orders') &&
              u.queryParameters['search'] == 'Client réel' &&
              u.queryParameters['kitchenId'] == 'kitchen-a',
        ),
        true,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('paid order appears in the active list after one polling cycle', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    var paid = false;
    final api = client((r) async {
      if (r.url.path.endsWith('/dashboard')) return ok(reportFixture(r.url));
      if (r.url.path.endsWith('/unread-count')) return ok({'count': 0});
      if (r.url.path.endsWith('/orders')) {
        return ok({
          'items': paid
              ? [
                  {
                    'id': 'paid-order',
                    'customer': {'displayName': 'Client commande payée'},
                    'items': [],
                    'status': 'CONFIRMED',
                    'paymentStatus': 'SUCCEEDED',
                    'productionStatus': 'QUEUED',
                    'total': 1500,
                  },
                ]
              : [],
          'total': paid ? 1 : 0,
          'page': 1,
          'limit': 25,
        });
      }
      return ok({'items': [], 'total': 0});
    });
    await tester.pumpWidget(
      MaterialApp(
        home: AdminShell(
          api: api,
          store: AdminStore(),
          user: const AdminUser(displayName: 'Admin', email: '', role: 'ADMIN'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Commandes').first);
    await tester.pumpAndSettle();
    expect(find.text('Client commande payée'), findsNothing);
    paid = true;
    await tester.pump(const Duration(seconds: 60));
    await tester.pumpAndSettle();
    expect(find.text('Client commande payée'), findsOneWidget);
  });
}

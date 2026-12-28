import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/core/admin_navigation.dart';
import 'package:miadounou_admin/core/live_sync.dart';
import 'package:miadounou_admin/features/orders/management/order_detail_view.dart';
import 'package:miadounou_admin/features/orders/record_history.dart';
import 'package:miadounou_admin/features/shell/linked_record.dart';
import 'package:miadounou_admin/features/shell/live_panels.dart';
import 'package:miadounou_admin/main.dart';

const _orderId = '11111111-1111-4111-8111-111111111111';

AdminApiClient _client(List<String> permissions) {
  final api = AdminApiClient(
    baseUrl: 'http://api.test/api/v1',
    client: MockClient(
      (r) async => http.Response(
        '{"data":{"items":[],"total":0,"page":1,"limit":25,"hasMore":false}}',
        200,
        headers: {'content-type': 'application/json'},
      ),
    ),
  );
  api.accessToken = 'test';
  api.permissions = permissions.toSet();
  return api;
}

void _desktop(WidgetTester tester) {
  tester.view.physicalSize = const Size(1400, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets(
    'le menu réel ne montre que les modules autorisés et masque l’assistant sans le droit du tableau de bord',
    (tester) async {
      _desktop(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: AdminShell(
            store: AdminStore(),
            api: _client(['catalog.read']),
            onSignOut: () async {},
            user: const AdminUser(
              displayName: 'Opérateur',
              email: '',
              role: 'STAFF',
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Catalogue'), findsOneWidget);
      expect(find.text('Paramètres'), findsOneWidget);
      for (final hidden in [
        'Finances',
        'Personnel',
        'Commandes',
        'Dispatch',
        'Assistant',
      ]) {
        expect(find.text(hidden), findsNothing, reason: hidden);
      }
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('le menu réel montre l’assistant à qui voit le tableau de bord', (
    tester,
  ) async {
    _desktop(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: AdminShell(
          store: AdminStore(),
          api: _client(['dashboard.read']),
          onSignOut: () async {},
          user: const AdminUser(
            displayName: 'Opérateur',
            email: '',
            role: 'STAFF',
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Assistant'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('la démonstration conserve le menu complet', (tester) async {
    _desktop(tester);
    await tester.pumpWidget(const MiadounouAdminApp(demo: true));
    await tester.pumpAndSettle();
    expect(find.text('Finances'), findsOneWidget);
    expect(find.text('Assistant'), findsOneWidget);
  });

  testWidgets('le lien d’une commande ouvre la fiche actionnable', (
    tester,
  ) async {
    _desktop(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LinkedRecord(
            api: _client(['orders.read']),
            page: 1,
            id: _orderId,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(OrderDetailView), findsOneWidget);
    expect(find.byType(RecordHistory), findsNothing);
    expect(
      tester.widget<OrderDetailView>(find.byType(OrderDetailView)).orderId,
      _orderId,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('la fiche commande propose de copier son propre lien', (
    tester,
  ) async {
    _desktop(tester);
    final api = _client(['orders.read']);
    final navigation = AdminNavigation(builder: (_) => const SizedBox());
    addTearDown(navigation.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: AdminNavigationScope(
          navigation: navigation,
          child: Scaffold(
            body: OrderDetailDialog(api: api, orderId: _orderId),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    final link = tester.widget<CopyAdminLink>(find.byType(CopyAdminLink));
    expect(link.location?.page, 1);
    expect(link.location?.id, _orderId);
    expect(tester.takeException(), isNull);
  });

  testWidgets('la barre de synchronisation ne nie plus le temps réel', (
    tester,
  ) async {
    _desktop(tester);
    final sync = AdminLiveSync(_client(['orders.read']));
    addTearDown(sync.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(child: LiveSyncIndicator(sync: sync)),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('live-sync')));
    await tester.pumpAndSettle();
    expect(find.textContaining('sans abonnement WebSocket'), findsNothing);
    expect(find.textContaining('60 s'), findsOneWidget);
  });
}

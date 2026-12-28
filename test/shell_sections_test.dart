import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/core/admin_navigation.dart';
import 'package:miadounou_admin/features/shell/linked_record.dart';
import 'package:miadounou_admin/features/shell/operations_page.dart';
import 'package:miadounou_admin/main.dart';

const _kitchen = '11111111-1111-4111-8111-111111111111';

void _desktop(WidgetTester tester, [Size size = const Size(1280, 900)]) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  test('chaque module apparaît une seule fois dans les sections', () {
    final pages = [
      for (final s in adminNavSections) ...s.entries.map((e) => e.page),
    ];
    expect(pages.toSet().length, pages.length);
    expect(pages.toSet(), {for (var p = 0; p <= 21; p++) p});
    expect(sectionOf(2)!.title, 'Opérations');
    expect(sectionOf(99), isNull);
    final labels = {
      for (final s in adminNavSections) ...s.entries.map((e) => e.label),
    };
    for (final s in adminNavSections) {
      expect(labels.contains(s.title), isFalse, reason: s.title);
    }
  });

  testWidgets('sidebar en sections ordonnées et fil de navigation', (
    tester,
  ) async {
    _desktop(tester);
    await tester.pumpWidget(const MiadounouAdminApp(demo: true));
    await tester.pumpAndSettle();
    final tops = [
      for (final s in adminNavSections)
        tester.getTopLeft(find.text(s.title, skipOffstage: false)).dy,
    ];
    expect(tops, [...tops]..sort());
    expect(find.text('Pilotage › Tableau de bord'), findsOneWidget);
    expect(find.byTooltip('Notifications'), findsOneWidget);
    expect(find.text('DÉMO LOCALE'), findsOneWidget);
  });

  testWidgets('session réelle : sections filtrées par permission, sans badge', (
    tester,
  ) async {
    _desktop(tester);
    final api = AdminApiClient(
      baseUrl: 'https://api.example.test/api/v1',
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'data': {'items': [], 'total': 0, 'orders': 0},
          }),
          200,
          headers: {'content-type': 'application/json'},
        ),
      ),
    )..accessToken = 'test';
    api.permissions = {'dashboard.read'};
    api.kitchenScope.configure(const [
      AdminDashboardKitchen(id: _kitchen, name: 'Cuisine Nord'),
    ], role: 'ADMIN');
    await tester.pumpWidget(
      MaterialApp(
        theme: adminTheme(),
        home: AdminShell(
          store: AdminStore(),
          api: api,
          user: const AdminUser(
            displayName: 'Opératrice',
            email: '',
            role: 'ADMIN',
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Pilotage'), findsOneWidget);
    expect(find.text('Opérations'), findsNothing);
    expect(find.text('Finance'), findsNothing);
    expect(find.text('API CORE'), findsNothing);
    expect(find.text('NON RACCORDÉ'), findsNothing);
  });

  testWidgets(
    'ouvrir puis fermer une fiche par la route ne recrée pas la page de la section',
    (tester) async {
      _desktop(tester);
      var lists = 0;
      final api = AdminApiClient(
        baseUrl: 'https://api.example.test/api/v1',
        client: MockClient((request) async {
          if (request.url.path.endsWith('/admin/customers')) lists++;
          return http.Response(
            jsonEncode({
              'data': {'items': [], 'total': 0, 'orders': 0, 'hasMore': false},
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      )..accessToken = 'test';
      api.permissions = {'dashboard.read', 'customers.read'};
      api.kitchenScope.configure(const [
        AdminDashboardKitchen(id: _kitchen, name: 'Cuisine Nord'),
      ], role: 'ADMIN');
      final navigation = AdminNavigation(
        builder: (_) => AdminShell(
          store: AdminStore(),
          api: api,
          user: const AdminUser(
            displayName: 'Opératrice',
            email: '',
            role: 'ADMIN',
          ),
        ),
      );
      await tester.pumpWidget(
        MaterialApp.router(
          theme: adminTheme(),
          routerDelegate: navigation,
          routeInformationParser: const AdminRouteParser(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      navigation.go(const AdminLocation(page: 10));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final page = tester.state(find.byType(OperationsPage));
      final loaded = lists;
      expect(loaded, greaterThan(0));

      navigation.go(const AdminLocation(page: 10, id: _kitchen));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(LinkedRecord), findsOneWidget);
      expect(tester.state(find.byType(OperationsPage)), same(page));

      Navigator.of(tester.element(find.byType(LinkedRecord))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(LinkedRecord), findsNothing);
      expect(navigation.location.id, isNull);
      expect(tester.state(find.byType(OperationsPage)), same(page));
      // La liste est relue à la fermeture (silencieusement), la fiche a pu la modifier.
      expect(lists, loaded + 1);
    },
  );
}

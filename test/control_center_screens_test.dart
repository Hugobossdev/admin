import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/settings/business_settings_page.dart';
import 'package:miadounou_admin/features/shell/operation_records.dart';
import 'package:miadounou_admin/features/system/system_page.dart';
import 'package:miadounou_admin/main.dart';

AdminApiClient client(
  http.Response Function(http.Request) handler,
  List<String> permissions,
) {
  final api = AdminApiClient(
    baseUrl: 'http://api.test/api/v1',
    client: MockClient((r) async => handler(r)),
  );
  api.accessToken = 'test';
  api.permissions = permissions.toSet();
  return api;
}

Widget host(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  test('les dates ISO sont lisibles et les autres valeurs inchangées', () {
    expect(displayValue('2026-11-06T10:42:39.761Z'), contains('/11/2026'));
    expect(displayValue('catalog.updated'), 'Catalogue — mise à jour');
    expect(displayValue('legacy_staff'), contains('historique'));
  });

  testWidgets(
    'en-tête sur téléphone : déconnexion visible, aucun débordement',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = client(
        (r) => http.Response(
          '{"data":{"items":[],"total":0,"page":1,"limit":25,"hasMore":false}}',
          200,
          headers: {'content-type': 'application/json'},
        ),
        ['catalog.read'],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: AdminShell(
            store: AdminStore(),
            api: api,
            onSignOut: () async {},
            user: const AdminUser(
              displayName: 'Opérateur',
              email: '',
              role: 'ADMIN',
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(find.byTooltip('Se déconnecter').hitTestable(), findsOneWidget);
      expect(
        find.byTooltip('Rechercher une commande').hitTestable(),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Paramètres : lecture seule sans settings.write, valeurs venues du serveur',
    (tester) async {
      final calls = <String>[];
      final api = client((r) {
        calls.add('${r.method} ${r.url.path}');
        return http.Response(
          '{"data":{"settings":{"name":"Maison réelle","lowStockThreshold":3,"stockStaleDays":2,"autoDisableOnStockOut":true,"version":4,"updatedAt":"2026-11-06T10:00:00.000Z"},"updatedBy":"Responsable","effective":{"currency":"XOF","serviceFee":0,"taxApplied":false,"kitchens":[]}}}',
          200,
          headers: {'content-type': 'application/json'},
        );
      }, ['settings.read']);
      await tester.pumpWidget(host(BusinessSettingsPanel(api: api)));
      await tester.pumpAndSettle();
      expect(calls, ['GET /api/v1/admin/settings']);
      expect(find.text('Maison réelle'), findsOneWidget);
      expect(find.textContaining('Lecture seule'), findsOneWidget);
      expect(find.text('Enregistrer'), findsNothing);
    },
  );

  testWidgets(
    'Supervision : affiche les états et masque la relance sans system.write',
    (tester) async {
      final api = client((r) {
        final body = switch (r.url.path) {
          '/api/v1/admin/system/status' => '{"data":{"generatedAt":"2026-11-06T10:00:00Z","dependencies":[{"name":"PostgreSQL","status":"up","latencyMs":3},{"name":"Redis","status":"down","latencyMs":9}],"integrations":[],"queues":[],"outbox":{"pending":2,"unprocessed":0}}}',
          '/api/v1/admin/system/endpoints' => '{"data":{"items":[{"name":"API vivante","httpStatus":200,"ok":true,"latencyMs":4}]}}',
          '/api/v1/admin/system/events' =>
            '{"data":{"items":[],"total":0,"hasMore":false}}',
          _ => '{"data":{"items":[]}}',
        };
        return http.Response(
          body,
          200,
          headers: {'content-type': 'application/json'},
        );
      }, ['system.read']);
      await tester.binding.setSurfaceSize(const Size(1000, 2000));
      await tester.pumpWidget(host(SystemPage(api: api)));
      await tester.pumpAndSettle();
      expect(find.text('PostgreSQL'), findsOneWidget);
      expect(find.text('Indisponible'), findsOneWidget);
      expect(find.text('API vivante'), findsOneWidget);
      expect(find.text('Relancer la synchronisation'), findsNothing);
      await tester.binding.setSurfaceSize(null);
    },
  );

  testWidgets(
    'Supervision : une erreur serveur est affichée, jamais de données inventées',
    (tester) async {
      final api = client(
        (_) => http.Response(
          '{"message":"Permission métier insuffisante."}',
          403,
          headers: {'content-type': 'application/json'},
        ),
        ['system.read'],
      );
      await tester.pumpWidget(host(SystemPage(api: api)));
      await tester.pumpAndSettle();
      expect(find.text('Réessayer'), findsOneWidget);
      expect(find.text('PostgreSQL'), findsNothing);
    },
  );
}

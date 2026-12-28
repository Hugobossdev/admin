import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/production/kitchen_mode.dart';
import 'package:miadounou_admin/main.dart';

const kitchen = '11111111-1111-4111-8111-111111111111';

http.Response ok(dynamic data) => http.Response(
  jsonEncode({'data': data}),
  200,
  headers: {'content-type': 'application/json'},
);

// Heure de création stable : le mode cuisine relit la liste à l'ouverture.
final _created = DateTime.now()
    .subtract(const Duration(minutes: 25))
    .toUtc()
    .toIso8601String();

Map<String, dynamic> ticket(
  String id,
  String status, {
  DateTime? due,
  List<Map<String, dynamic>> lines = const [],
  bool checked = false,
}) => {
  'id': id,
  'orderId': 'fbd188d7-0000-4000-8000-00000000000$id',
  'status': status,
  'version': 3,
  'createdAt': _created,
  if (due != null) 'expectedReadyAt': due.toUtc().toIso8601String(),
  'preparation': {
    'lines': lines,
    if (checked) 'quality': {'at': 'x'},
    if (checked) 'packaging': {'at': 'x'},
  },
  'order': {'items': [], 'instructions': ''},
};

void main() {
  testWidgets(
    'mode cuisine : chrono en retard, Démarrer et Marquer prête selon le serveur',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final posts = <String>[];
      final api = AdminApiClient(
        baseUrl: 'https://api.example.test/api/v1',
        client: MockClient((request) async {
          if (request.method == 'POST') {
            posts.add('${request.url.path} ${request.body}');
            return ok({});
          }
          if (request.url.path.endsWith('/admin/kds/tickets')) {
            return ok({
              'items': [
                ticket(
                  '1',
                  'QUEUED',
                  due: DateTime.now().subtract(const Duration(minutes: 5)),
                ),
                ticket(
                  '2',
                  'PREPARING',
                  lines: [
                    {'state': 'DONE', 'station': 'grill'},
                  ],
                  checked: true,
                ),
                ticket(
                  '3',
                  'PREPARING',
                  lines: [
                    {'state': 'ACTIVE', 'station': 'grill'},
                  ],
                ),
              ],
              'total': 3,
            });
          }
          return ok({'items': [], 'total': 0});
        }),
      )..accessToken = 'test';
      api.permissions = {'production.write'};
      api.kitchenScope.configure(const [
        AdminDashboardKitchen(id: kitchen, name: 'Cuisine Nord'),
      ], role: 'ADMIN');
      api.kitchenScope.select(kitchen);
      final controller = AdminKdsController(api);
      addTearDown(controller.dispose);
      await controller.load();
      final connected = ValueNotifier(true);
      addTearDown(connected.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: adminTheme(),
          home: KitchenModeScreen(
            api: api,
            controller: controller,
            connected: connected,
          ),
        ),
      );
      await tester.pump();

      expect(find.text('25 min'), findsNWidgets(3));
      expect(find.textContaining('retard · prévue'), findsOneWidget);
      expect(find.byKey(const ValueKey('kitchen-start-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('kitchen-complete-2')), findsOneWidget);
      // Lignes non terminées : pas de « Marquer prête », le suivi s'ouvre.
      expect(find.byKey(const ValueKey('kitchen-complete-3')), findsNothing);
      expect(find.byKey(const ValueKey('kitchen-details-3')), findsOneWidget);
      expect(find.textContaining('Lecture seule'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const ValueKey('kitchen-start-1')));
      await tester.pump(const Duration(milliseconds: 300));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      // L'action passe par le registre des reprises (intention enregistrée
      // avant l'appel métier) : on vérifie que c'est bien « kds.start ».
      expect(
        posts.single,
        allOf(contains('/admin/mutation-intents'), contains('kds.start')),
      );
    },
  );

  testWidgets('vue globale : lecture seule, aucune action de production', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = AdminApiClient(
      baseUrl: 'https://api.example.test/api/v1',
      client: MockClient(
        (_) async => ok({
          'items': [ticket('1', 'QUEUED')],
          'total': 1,
        }),
      ),
    )..accessToken = 'test';
    api.permissions = {'production.write'};
    api.kitchenScope.configure(const [
      AdminDashboardKitchen(id: kitchen, name: 'Cuisine Nord'),
    ], role: 'ADMIN');
    api.kitchenScope.select(null);
    final controller = AdminKdsController(api);
    addTearDown(controller.dispose);
    await controller.load();
    final connected = ValueNotifier(false);
    addTearDown(connected.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: KitchenModeScreen(
          api: api,
          controller: controller,
          connected: connected,
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('Lecture seule'), findsOneWidget);
    expect(find.byKey(const ValueKey('kitchen-start-1')), findsNothing);
    expect(find.text('Ouvrir le suivi'), findsOneWidget);
    expect(find.text('Relecture 30 s'), findsOneWidget);
  });

  testWidgets(
    'mode cuisine : tous les tickets actifs, pas seulement la première page de 25',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final tickets = [for (var i = 1; i <= 30; i++) ticket('$i', 'QUEUED')];
      final api = AdminApiClient(
        baseUrl: 'https://api.example.test/api/v1',
        client: MockClient((request) async {
          final page = int.parse(request.url.queryParameters['page']!);
          final limit = int.parse(request.url.queryParameters['limit']!);
          return ok({
            'items': tickets.skip((page - 1) * limit).take(limit).toList(),
            'total': tickets.length,
            'page': page,
          });
        }),
      )..accessToken = 'test';
      api.kitchenScope.configure(const [
        AdminDashboardKitchen(id: kitchen, name: 'Cuisine Nord'),
      ], role: 'ADMIN');
      api.kitchenScope.select(kitchen);
      final controller = AdminKdsController(api);
      addTearDown(controller.dispose);
      await controller.load();
      expect(controller.items, hasLength(25));
      final connected = ValueNotifier(true);
      addTearDown(connected.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: KitchenModeScreen(
            api: api,
            controller: controller,
            connected: connected,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(controller.items, hasLength(30));
      // Compteur de la colonne « À préparer ».
      expect(find.text('30'), findsOneWidget);
      // À la sortie, la page KDS retrouve sa pagination.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      expect(controller.items, hasLength(25));
    },
  );
}

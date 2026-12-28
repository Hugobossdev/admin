import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/production/kitchen_busy_bar.dart';
import 'package:miadounou_admin/main.dart';

const KitchenBusy off = (extraMinutes: 0, until: null);
KitchenBusy on(int minutes) =>
    (extraMinutes: minutes, until: DateTime(2099, 1, 1, 14, 5));

Future<void> pump(
  WidgetTester tester, {
  required Future<KitchenBusy> Function() load,
  Future<KitchenBusy> Function(int minutes)? save,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: KitchenBusyBar(load: load, save: save ?? (m) async => on(m)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the team turns busy mode on by choosing the minutes', (
    tester,
  ) async {
    final asked = <int>[];
    await pump(
      tester,
      load: () async => off,
      save: (m) async {
        asked.add(m);
        return on(m);
      },
    );
    expect(find.textContaining('jusqu’à'), findsNothing);
    await tester.tap(find.text('Cuisine chargée'));
    await tester.pumpAndSettle();
    for (final label in ['+10 min', '+15 min', '+20 min', '+30 min']) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.tap(find.text('+15 min'));
    await tester.pumpAndSettle();
    expect(asked, [15]);
    expect(
      find.text('Cuisine chargée : +15 min jusqu’à 14 h 05'),
      findsOneWidget,
    );
  });

  testWidgets('a running busy mode shows its end and can be stopped', (
    tester,
  ) async {
    final asked = <int>[];
    await pump(
      tester,
      load: () async => on(20),
      save: (m) async {
        asked.add(m);
        return off;
      },
    );
    expect(
      find.text('Cuisine chargée : +20 min jusqu’à 14 h 05'),
      findsOneWidget,
    );
    await tester.tap(find.text('Arrêter'));
    await tester.pumpAndSettle();
    expect(asked, [0]);
    expect(find.textContaining('jusqu’à'), findsNothing);
    expect(find.text('Cuisine chargée'), findsOneWidget);
  });

  testWidgets('a refused change is said and the state is kept', (tester) async {
    await pump(
      tester,
      load: () async => off,
      save: (_) async =>
          throw const AdminApiException(409, 'CONFLICT', 'Cuisine inactive.'),
    );
    await tester.tap(find.text('Cuisine chargée'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('+10 min'));
    await tester.pumpAndSettle();
    expect(find.text('Cuisine inactive.'), findsOneWidget);
    expect(find.textContaining('jusqu’à'), findsNothing);
  });

  testWidgets('an older server without the route shows nothing', (
    tester,
  ) async {
    await pump(
      tester,
      load: () async =>
          throw const AdminApiException(404, 'NOT_FOUND', 'Introuvable'),
    );
    expect(find.text('Cuisine chargée'), findsNothing);
  });

  testWidgets('another failure is said and can be retried', (tester) async {
    var calls = 0;
    await pump(
      tester,
      load: () async {
        if (calls++ == 0) throw Exception('réseau');
        return on(10);
      },
    );
    expect(find.text('État « cuisine chargée » indisponible.'), findsOneWidget);
    await tester.tap(find.text('Réessayer'));
    await tester.pumpAndSettle();
    expect(
      find.text('Cuisine chargée : +10 min jusqu’à 14 h 05'),
      findsOneWidget,
    );
  });

  testWidgets('a change made on another screen appears at the next refresh', (
    tester,
  ) async {
    var state = off;
    final refresh = ValueNotifier(0);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KitchenBusyBar(
            load: () async => state,
            save: (m) async => on(m),
            refresh: refresh,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('jusqu’à'), findsNothing);
    state = on(30);
    refresh.value++;
    await tester.pumpAndSettle();
    expect(
      find.text('Cuisine chargée : +30 min jusqu’à 14 h 05'),
      findsOneWidget,
    );
  });

  testWidgets('the banner leaves when the mode reaches its end', (
    tester,
  ) async {
    final until = DateTime.now().add(const Duration(minutes: 1));
    await pump(tester, load: () async => (extraMinutes: 15, until: until));
    expect(find.text('Arrêter'), findsOneWidget);
    await tester.pump(const Duration(minutes: 2));
    expect(find.text('Arrêter'), findsNothing);
    expect(find.text('Cuisine chargée'), findsOneWidget);
  });

  testWidgets(
    'the production screen offers it only to the team of a chosen kitchen',
    (tester) async {
      AdminApiClient api(Set<String> permissions, {bool chosen = true}) {
        final client =
            AdminApiClient(
                baseUrl: 'https://api.test/api/v1',
                client: MockClient(
                  (request) async => http.Response(
                    jsonEncode({
                      'data': request.url.path.endsWith('/kds/busy')
                          ? {'extraMinutes': 0, 'until': null}
                          : {'items': [], 'total': 0},
                    }),
                    200,
                    headers: {'content-type': 'application/json'},
                  ),
                ),
              )
              ..accessToken = 'token'
              ..permissions = permissions
              ..kitchenScope.configure([
                const AdminDashboardKitchen(id: 'k1', name: 'Cuisine'),
                const AdminDashboardKitchen(id: 'k2', name: 'Autre'),
              ], role: 'ADMIN');
        client.kitchenScope.select(chosen ? 'k1' : null);
        return client;
      }

      Future<void> show(AdminApiClient client) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: RemoteKitchenPage(key: UniqueKey(), api: client),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await show(api({'production.read', 'production.write'}));
      expect(find.text('Cuisine chargée'), findsOneWidget);
      await show(api({'production.read'}));
      expect(find.text('Cuisine chargée'), findsNothing);
      await show(api({'production.read', 'production.write'}, chosen: false));
      expect(find.byType(KitchenBusyBar), findsNothing);
    },
  );

  test('the API reads and sets busy mode for the selected kitchen', () async {
    final seen = <http.Request>[];
    final api = AdminApiClient(
      baseUrl: 'https://api.test/api/v1',
      client: MockClient((request) async {
        seen.add(request);
        return http.Response(
          jsonEncode({
            'data': {
              'kitchenId': 'k1',
              'extraMinutes': 15,
              'until': '2026-12-27T14:00:00.000Z',
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    api.accessToken = 'token';
    api.kitchenScope.configure([
      const AdminDashboardKitchen(id: 'k1', name: 'Cuisine'),
    ], role: 'ADMIN');
    api.kitchenScope.select('k1');

    final state = await api.fetchKitchenBusy();
    expect(state.extraMinutes, 15);
    expect(state.until, DateTime.utc(2026, 12, 27, 14).toLocal());
    expect(seen.single.method, 'GET');
    expect(seen.single.url.path, '/api/v1/admin/kds/busy');
    expect(seen.single.url.queryParameters['kitchenId'], 'k1');

    await api.setKitchenBusy(15);
    expect(seen.last.method, 'POST');
    expect(seen.last.url.path, '/api/v1/admin/kds/busy');
    expect(jsonDecode(seen.last.body), {'minutes': 15, 'kitchenId': 'k1'});
    expect(seen.last.headers['Idempotency-Key'], isNotEmpty);
  });
}

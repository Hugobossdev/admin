import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/dashboard/demand_forecast_card.dart';
import 'package:miadounou_admin/main.dart';

// 27/12/2026 est un dimanche.
Map<String, dynamic> _json({bool enough = true, bool today = true}) => {
  'day': today ? '2026-12-27' : '2026-12-28',
  'timeZone': 'Africa/Porto-Novo',
  'weeks': enough ? 4 : 1,
  'enough': enough,
  'total': enough ? 20 : null,
  'peakHour': enough ? 12 : null,
  'hours': [
    for (var hour = 0; hour < 24; hour++)
      {
        'hour': hour,
        'expected': !enough ? null : const {12: 11, 13: 8, 19: 1}[hour] ?? 0,
        'actual': !today || hour > 13 ? null : const {12: 9, 13: 2}[hour] ?? 0,
      },
  ],
};

AdminDemandForecast _forecast({bool enough = true, bool today = true}) =>
    AdminDemandForecast.fromJson(_json(enough: enough, today: today));

Future<void> _pump(
  WidgetTester tester,
  Future<AdminDemandForecast> Function(bool tomorrow) load,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(child: DemandForecastCard(load: load)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test(
    'la prévision se lit pour la cuisine sélectionnée et le jour demandé',
    () async {
      final seen = <Uri>[];
      final api =
          AdminApiClient(
              baseUrl: 'http://api.test/api/v1',
              client: MockClient((r) async {
                seen.add(r.url);
                return http.Response(
                  jsonEncode({'data': _json()}),
                  200,
                  headers: {'content-type': 'application/json'},
                );
              }),
            )
            ..accessToken = 'test'
            ..kitchenScope.configure(const [
              AdminDashboardKitchen(id: 'k1', name: 'Cuisine'),
            ], role: 'ADMIN')
            ..kitchenScope.select('k1');
      final f = await api.fetchDemandForecast(tomorrow: true);
      expect(seen.single.path, endsWith('/admin/dashboard/demand-forecast'));
      expect(seen.single.queryParameters['day'], 'tomorrow');
      expect(seen.single.queryParameters['kitchenId'], 'k1');
      expect(
        (f.day, f.weeks, f.enough, f.total, f.peakHour),
        ('2026-12-27', 4, true, 20, 12),
      );
      expect(f.hours[12], (hour: 12, expected: 11, actual: 9));
      expect(f.hours[14], (hour: 14, expected: 0, actual: null));
    },
  );

  testWidgets('la carte donne le total, la pointe et les heures utiles', (
    tester,
  ) async {
    final asked = <bool>[];
    await _pump(tester, (tomorrow) async {
      asked.add(tomorrow);
      return _forecast();
    });
    expect(asked, [false]);
    expect(find.text('Commandes attendues'), findsOneWidget);
    expect(
      find.text('Environ 20 commandes · pointe vers 12 h (environ 11)'),
      findsOneWidget,
    );
    expect(find.text('12 h'), findsOneWidget);
    expect(find.text('11 · 9 reçues'), findsOneWidget);
    expect(find.text('8 · 2 reçues'), findsOneWidget);
    // Heure à venir : l'estimation seule.
    expect(find.text('19 h'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    // Hors de la plage utile (12 h à 19 h) : pas de ligne.
    expect(find.text('3 h'), findsNothing);
    expect(
      find.text(
        'Moyenne des 4 derniers dimanches. Une estimation, pas une promesse.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('« Demain » relit le serveur pour le lendemain', (tester) async {
    final asked = <bool>[];
    await _pump(tester, (tomorrow) async {
      asked.add(tomorrow);
      return _forecast(today: !tomorrow);
    });
    await tester.tap(find.text('Demain'));
    await tester.pumpAndSettle();
    expect(asked, [false, true]);
    expect(find.textContaining('reçues'), findsNothing);
    expect(
      find.text(
        'Moyenne des 4 derniers lundis. Une estimation, pas une promesse.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('sans historique suffisant, aucun chiffre', (tester) async {
    await _pump(tester, (_) async => _forecast(enough: false));
    expect(
      find.text('Pas assez d’historique pour ce jour de la semaine.'),
      findsOneWidget,
    );
    expect(find.textContaining('Environ'), findsNothing);
    expect(find.text('12 h'), findsNothing);
  });

  testWidgets('aucune commande attendue : la carte le dit', (tester) async {
    final quiet = _json()
      ..['total'] = 0
      ..['peakHour'] = null
      ..['hours'] = [
        for (var hour = 0; hour < 24; hour++)
          {'hour': hour, 'expected': 0, 'actual': null},
      ];
    await _pump(tester, (_) async => AdminDemandForecast.fromJson(quiet));
    expect(find.text('Aucune commande attendue.'), findsOneWidget);
  });

  testWidgets('serveur sans la route (404) : la carte disparaît sans erreur', (
    tester,
  ) async {
    await _pump(
      tester,
      (_) async => throw const AdminApiException(404, 'NOT_FOUND', 'Absent'),
    );
    expect(find.text('Commandes attendues'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('une panne se voit et se réessaie', (tester) async {
    var calls = 0;
    await _pump(tester, (_) async {
      if (calls++ == 0) throw const AdminApiException(500, 'ERR', 'Panne');
      return _forecast();
    });
    expect(find.text('Commandes attendues'), findsOneWidget);
    expect(find.text('Prévision indisponible.'), findsOneWidget);
    await tester.tap(find.text('Réessayer'));
    await tester.pumpAndSettle();
    expect(find.text('Prévision indisponible.'), findsNothing);
    expect(find.text('11 · 9 reçues'), findsOneWidget);
  });

  testWidgets('faible volume : décimales à la française et singuliers', (
    tester,
  ) async {
    final small = _json()
      ..['total'] = 1.5
      ..['hours'] = [
        for (var hour = 0; hour < 24; hour++)
          {
            'hour': hour,
            'expected': hour == 12 ? 0.3 : 0,
            'actual': hour > 13 ? null : (hour == 12 ? 1 : 0),
          },
      ];
    await _pump(tester, (_) async => AdminDemandForecast.fromJson(small));
    expect(
      find.text('Environ 1,5 commande · pointe vers 12 h (environ 0,3)'),
      findsOneWidget,
    );
    expect(find.text('0,3 · 1 reçue'), findsOneWidget);
  });

  testWidgets(
    'un tableau de bord actualisé relit la prévision du jour choisi',
    (tester) async {
      final asked = <bool>[];
      Widget card(int revision) => MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DemandForecastCard(
              revision: revision,
              load: (tomorrow) async {
                asked.add(tomorrow);
                return _forecast(today: !tomorrow);
              },
            ),
          ),
        ),
      );
      await tester.pumpWidget(card(1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Demain'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(card(1));
      await tester.pumpAndSettle();
      expect(asked, [false, true]);
      await tester.pumpWidget(card(2));
      await tester.pumpAndSettle();
      expect(asked, [false, true, true]);
    },
  );

  testWidgets('le tableau de bord montre la prévision quand il peut la lire', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var reads = 0;
    Widget page(Future<AdminDemandForecast> Function(bool)? load) =>
        MaterialApp(
          home: Scaffold(
            body: DashboardPage(
              store: AdminStore(),
              goTo: (_) {},
              dashboard: AdminDashboardSnapshot.fromJson({'orders': 3}),
              loadForecast: load,
            ),
          ),
        );
    await tester.pumpWidget(page(null));
    await tester.pumpAndSettle();
    expect(find.text('Commandes attendues'), findsNothing);
    Future<AdminDemandForecast> load(bool _) async {
      reads++;
      return _forecast();
    }

    await tester.pumpWidget(page(load));
    await tester.pumpAndSettle();
    expect(find.text('Commandes attendues'), findsOneWidget);
    expect(find.text('11 · 9 reçues'), findsOneWidget);
    // « Actualiser » apporte un nouvel instantané : la prévision suit.
    await tester.pumpWidget(page(load));
    await tester.pumpAndSettle();
    expect(reads, 2);
  });

  testWidgets('en session réelle, le tableau de bord demande la prévision', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final paths = <String>[];
    final api =
        AdminApiClient(
            baseUrl: 'http://api.test/api/v1',
            client: MockClient((r) async {
              paths.add(r.url.path);
              return http.Response(
                jsonEncode({
                  'data': r.url.path.endsWith('/demand-forecast')
                      ? _json()
                      : {'items': [], 'orders': 3},
                }),
                200,
                headers: {'content-type': 'application/json'},
              );
            }),
          )
          ..accessToken = 'test'
          ..permissions = {'dashboard.read'}
          ..kitchenScope.configure(const [
            AdminDashboardKitchen(id: 'k1', name: 'Cuisine'),
          ], role: 'ADMIN');
    await tester.pumpWidget(
      MaterialApp(
        home: AdminShell(
          store: AdminStore(),
          api: api,
          onSignOut: () async {},
          user: const AdminUser(displayName: 'Admin', email: '', role: 'ADMIN'),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(paths.where((p) => p.endsWith('/demand-forecast')), hasLength(1));
    expect(find.text('Commandes attendues'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}

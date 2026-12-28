import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/dispatch/dispatch_detail.dart';
import 'package:miadounou_admin/features/dispatch/dispatch_labels.dart';
import 'package:miadounou_admin/features/orders/management/order_vocabulary.dart'
    show formatDateTime;
import 'package:miadounou_admin/features/shell/operation_actions.dart';
import 'package:miadounou_admin/features/shell/operation_form.dart';

http.Response ok(dynamic data) => http.Response(
  jsonEncode({'data': data}),
  200,
  headers: {'content-type': 'application/json'},
);
Map<String, dynamic> job({String status = 'AT_PICKUP', DateTime? expiry}) => {
  'delivery': {
    'id': 'job',
    'orderId': 'order',
    'driverId': 'driver',
    'status': status,
    'fee': 750,
  },
  'order': {'productionStatus': 'READY', 'paymentStatus': 'SUCCEEDED'},
  'pickup': {
    'eligible': status == 'AT_PICKUP',
    'state': expiry == null ? 'NONE' : 'VALID',
    'expiresAt': expiry?.toIso8601String(),
    'attemptsRemaining': 5,
  },
  'incidents': [],
};
AdminApiClient client(Future<http.Response> Function(http.Request) handler) =>
    AdminApiClient(
        baseUrl: 'http://localhost/api/v1',
        client: MockClient(handler),
      )
      ..accessToken = 'synthetic'
      ..permissions = {
        'dispatch.read',
        'dispatch.write',
        'drivers.read',
        'drivers.write',
      }
      ..kitchenScope.configure(const [
        AdminDashboardKitchen(id: 'a', name: 'A'),
        AdminDashboardKitchen(id: 'b', name: 'B'),
      ], role: 'ADMIN')
      ..kitchenScope.select('a');
Future<void> press(WidgetTester tester, String label) async {
  final f = find.text(label);
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  test('dispatch state determines offer/assign/transfer actions', () {
    expect(
      operationsFor('/admin/dispatch/jobs', {
        'id': 'a',
        'status': 'UNASSIGNED',
      }, 'STAFF').map((a) => a.operation),
      ['dispatch.offer', 'dispatch.assign'],
    );
    expect(
      operationsFor('/admin/dispatch/jobs', {
        'id': 'a',
        'status': 'AT_PICKUP',
      }, 'STAFF').single.operation,
      'dispatch.reassign',
    );
    // After pickup, the only dispatch action is declaring a failed delivery.
    expect(
      operationsFor('/admin/dispatch/jobs', {
        'id': 'a',
        'status': 'PICKED_UP',
      }, 'STAFF').map((a) => a.path),
      ['/admin/dispatch/jobs/a/fail'],
    );
  });
  testWidgets('pickup is explicit and is cleared by a kitchen change', (
    tester,
  ) async {
    DateTime? expiry;
    var issued = 0;
    final api = client((r) async {
      if (r.url.path.endsWith('/offers')) return ok([]);
      if (r.method == 'POST') {
        issued++;
        expiry = DateTime.now().add(const Duration(seconds: 2));
        return ok({'code': '123456', 'expiresAt': expiry!.toIso8601String()});
      }
      return ok(job(expiry: expiry));
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DispatchDetail(api: api, id: 'job'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(issued, 0);
    await press(tester, 'Émettre le code de retrait');
    expect(find.text('123 456'), findsOneWidget);
    expect(find.byKey(const ValueKey('pickup-qr')), findsOneWidget);
    api.kitchenScope.select('b');
    await tester.pump();
    expect(find.text('123 456'), findsNothing);
    expect(find.textContaining('Le périmètre ou la session'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('a handover photo opens through a short private link', (
    tester,
  ) async {
    final paths = <String>[];
    final api = client((r) async {
      paths.add(r.url.path);
      if (r.url.path.endsWith('/offers')) return ok([]);
      if (r.url.path.endsWith('/proof-photo')) {
        return ok({
          'url': 'https://files.example.test/p.jpg',
          'expiresIn': 120,
        });
      }
      final data = job(status: 'DELIVERED');
      data['delivery']['hasProofPhoto'] = true;
      return ok(data);
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DispatchDetail(api: api, id: 'job'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await press(tester, 'Voir la photo de remise');
    expect(paths, contains('/api/v1/admin/dispatch/jobs/job/proof-photo'));
    expect(find.text('Ouvrir la photo'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('pending sensitive response cannot survive a session change', (
    tester,
  ) async {
    final response = Completer<http.Response>();
    final api = client((r) async {
      if (r.url.path.endsWith('/offers')) return ok([]);
      if (r.method == 'POST') return response.future;
      return ok(job());
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DispatchDetail(api: api, id: 'job'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Émettre le code de retrait'));
    await tester.tap(find.text('Émettre le code de retrait'));
    await tester.pump();
    api.sessionVersion.value++;
    await tester.pump();
    response.complete(
      ok({
        'code': 'must-not-appear',
        'expiresAt': DateTime.now()
            .add(const Duration(minutes: 10))
            .toIso8601String(),
      }),
    );
    await tester.pumpAndSettle();
    expect(find.text('must-not-appear'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'stale GPS never calls the map provider; no collection endpoint',
    (tester) async {
      final paths = <String>[];
      final api = client((r) async {
        paths.add(r.url.path);
        if (r.url.path.endsWith('/offers')) return ok([]);
        if (r.url.path.endsWith('/tracking')) {
          return ok({'state': 'STALE', 'point': null});
        }
        return ok(job());
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DispatchDetail(api: api, id: 'job'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await press(tester, 'Consulter la position');
      expect(find.text('Suivi : Position périmée'), findsOneWidget);
      expect(
        paths.any((p) => p.endsWith('/map') || p.endsWith('/location')),
        false,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'fresh GPS is drawn from the authorised point; no map image is requested',
    (tester) async {
      final paths = <String>[];
      final expiry = DateTime.now().add(const Duration(seconds: 60));
      final api = client((r) async {
        paths.add(r.url.path);
        if (r.url.path.endsWith('/offers')) return ok([]);
        if (r.url.path.endsWith('/tracking')) {
          return ok({
            'state': 'FRESH',
            'point': {
              'driverId': 'driver',
              'latitude': 5.36021,
              'longitude': -3.96744,
              'recordedAt': DateTime.now().toIso8601String(),
              'expiresAt': expiry.toIso8601String(),
            },
          });
        }
        return ok(job());
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DispatchDetail(api: api, id: 'job'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await press(tester, 'Consulter la position');
      expect(find.text('Position : 5.36021, -3.96744'), findsOneWidget);
      expect(find.textContaining('Position valable jusqu’à'), findsOneWidget);
      expect(paths.any((p) => p.endsWith('/map')), false);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'fiche livreur: sections affichées avec les données, masquées sinon',
    (tester) async {
      Future<void> open(Map<String, dynamic> extra) async {
        final api = client(
          (r) async => ok({
            'profile': {
              'userId': 'driver',
              'fullName': 'Fiche test',
              'status': 'APPROVED',
            },
            'activeDeliveries': 0,
            'history': [],
            ...extra,
          }),
        )..permissions = {'drivers.read'};
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: DispatchDetail(api: api, id: 'driver', driver: true),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await open({
        'contact': {'phone': '+22890000000', 'email': 'a@b.test'},
        'balance': {
          'earned': 12500,
          'paid': 2500,
          'due': 10000,
          'available': 7000,
          'cashOwed': 3000,
        },
        'stats': {
          'delivered': 4,
          'failed': 1,
          'offers': {'accepted': 5, 'rejected': 2, 'expired': 3},
          'incidents': 6,
        },
        'decisions': [
          {
            'action': 'driver.suspended',
            'createdAt': '2026-11-20T10:00:00Z',
            'author': 'Awa',
            'reason': 'Retards',
          },
          {
            'action': 'driver.approved',
            'createdAt': '2026-11-19T10:00:00Z',
            'author': 'Système',
            'reason': null,
          },
        ],
      });
      for (final t in [
        'Contact',
        'Soldes',
        'Activité',
        'Historique des décisions',
        '+22890000000',
        'a@b.test',
      ]) {
        expect(find.text(t), findsOneWidget, reason: t);
      }
      expect(find.text('Gains : 12 500 F'), findsOneWidget);
      expect(find.text('Espèces à remettre : 3 000 F'), findsOneWidget);
      expect(find.text('Offres expirées : 3'), findsOneWidget);
      expect(find.text('Incidents signalés : 6'), findsOneWidget);
      expect(
        find.textContaining('Compte suspendu · par Awa · Motif : Retards'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Dossier validé · par Système'),
        findsOneWidget,
      );

      expect(find.text('Dernière activité : jamais'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await open({
        'profile': {
          'userId': 'driver',
          'fullName': 'Fiche test',
          'status': 'APPROVED',
          'lastSeenAt': '2026-11-20T10:30:00.000Z',
        },
      });
      expect(
        find.text(
          'Dernière activité : ${formatDateTime(DateTime.parse('2026-11-20T10:30:00.000Z'))}',
        ),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      await open({'contact': null, 'balance': null});
      expect(find.text('Contact'), findsNothing);
      expect(find.text('Soldes'), findsNothing);
      expect(find.text('Activité'), findsNothing);
      expect(find.text('Historique des décisions'), findsNothing);
    },
  );
  testWidgets(
    'dossier private link requires review right and history follows pagination',
    (tester) async {
      final offsets = <String?>[];
      final api = client((r) async {
        offsets.add(r.url.queryParameters['offset']);
        expect(r.url.queryParameters['kitchenId'], 'a');
        return ok({
          'profile': {
            'userId': 'driver',
            'fullName': 'Dossier test',
            'status': 'SUSPENDED',
            'documents': [
              {'kind': 'IDENTITY', 'fileId': 'f'},
            ],
          },
          'activeDeliveries': 0,
          'history': r.url.queryParameters['offset'] == '0'
              ? List.generate(
                  13,
                  (i) => {'id': 'j$i', 'orderId': 'o$i', 'status': 'DELIVERED'},
                )
              : [],
        });
      })..permissions = {'drivers.read'};
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DispatchDetail(api: api, id: 'driver', driver: true),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Préparer le téléchargement'), findsNothing);
      await press(tester, 'Suivant');
      expect(offsets, ['0', '12']);
      expect(find.text('Aucune mission dans ce périmètre.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'candidate selector is bounded and disables unavailable drivers',
    (tester) async {
      final offsets = <String?>[];
      final api = client((r) async {
        offsets.add(r.url.queryParameters['offset']);
        return ok(
          List.generate(
            26,
            (i) => {
              'userId': 'd$i',
              'fullName': 'Livreur $i',
              'eligible': i != 0,
              'reasons': i == 0 ? ['ACTIVE_DELIVERY'] : [],
              'pendingOffer': false,
            },
          ),
        );
      });
      final action = operationsFor('/admin/dispatch/jobs', {
        'id': 'job',
        'status': 'UNASSIGNED',
      }, 'STAFF').first;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OperationDialog(
              api: api,
              action: action,
              record: const {'id': 'job'},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(offsets, ['0']);
      final select = tester.widget<DropdownButton<String>>(
        find.byType(DropdownButton<String>),
      );
      expect(select.items!.first.enabled, false);
      await press(tester, 'Suivant');
      expect(offsets, ['0', '25']);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'dossier edit form is prefilled, sends a PATCH and shows server errors',
    (tester) async {
      final calls = <http.Request>[];
      var fail = true;
      final api = client((r) async {
        if (r.method == 'PATCH') {
          calls.add(r);
          return fail
              ? http.Response(
                  jsonEncode({
                    'error': {
                      'code': 'CONFLICT',
                      'message': 'Le dossier ne contient pas les pièces exigées pour ce véhicule.',
                    },
                  }),
                  409,
                  headers: {'content-type': 'application/json'},
                )
              : ok({});
        }
        return ok({
          'profile': {
            'userId': 'driver',
            'fullName': 'Dossier test',
            'status': 'APPROVED',
            'city': 'Lomé',
            'vehicleType': 'MOTORCYCLE',
            'vehiclePlate': 'TG-1',
            'documents': [],
          },
          'activeDeliveries': 0,
          'history': [],
        });
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DispatchDetail(api: api, id: 'driver', driver: true),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await press(tester, 'Modifier le dossier');
      expect(find.text('Lomé'), findsOneWidget);
      expect(find.text('TG-1'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Motif (3 à 500 caractères)'),
        'Demande du livreur',
      );
      await press(tester, 'Confirmer');
      expect(
        find.text(
          'Le dossier ne contient pas les pièces exigées pour ce véhicule.',
        ),
        findsOneWidget,
      );
      fail = false;
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Immatriculation'),
        '',
      );
      await press(tester, 'Confirmer');
      expect(calls.length, 2);
      expect(calls.last.url.path, endsWith('/admin/drivers/driver'));
      expect(jsonDecode(calls.last.body), {
        'city': 'Lomé',
        'vehicleType': 'MOTORCYCLE',
        'vehiclePlate': '',
        'reason': 'Demande du livreur',
      });
      expect(
        calls.last.headers['Idempotency-Key'] ??
            calls.last.headers['idempotency-key'],
        isNotEmpty,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  test(
    'ligne de mission : livreur nommé, attente, cuisine, repli sans champs',
    () {
      final now = DateTime(2026, 12, 3, 12, 30);
      final row = {
        'orderId': 'fbd188d7-0000-4000-8000-000000000001',
        'status': 'OFFERED',
        'driverId': '3c379e3f-0000-4000-8000-000000000002',
        'driverName': 'Koffi A.',
        'district': 'Cocody',
        'productionStatus': 'PREPARING',
        'estimatedReadyAt': DateTime(2026, 12, 3, 12, 45).toIso8601String(),
        'createdAt': DateTime(2026, 12, 3, 12, 8).toIso8601String(),
      };
      expect(missionValue('driverId', row, now), 'Koffi A.');
      expect(missionValue('district', row, now), 'Cocody');
      expect(
        missionValue('productionStatus', row, now),
        'En préparation · vers 12:45',
      );
      expect(missionValue('createdAt', row, now), '22 min · depuis 12:08');
      expect(missionValue('orderId', row, now), '#FBD188D7');
      expect(
        missionValue('createdAt', {
          ...row,
          'createdAt': DateTime(2026, 11, 17, 20, 58).toIso8601String(),
        }, now),
        '15 j · depuis le 17/11',
      );
      // API pas encore à jour : identifiant court, tirets, jamais d'erreur.
      final old = {'driverId': null, 'status': 'UNASSIGNED', 'createdAt': 'x'};
      expect(missionValue('driverId', old, now), 'Non attribuée');
      expect(missionValue('district', old, now), '—');
      expect(missionValue('productionStatus', old, now), '—');
      expect(missionValue('createdAt', old, now), '—');
    },
  );
}

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/core/dispatch_tracking.dart';
import 'package:miadounou_admin/features/shell/dispatch_tracking_panel.dart';
import 'package:miadounou_admin/features/shell/operations_page.dart';

const id = '11111111-1111-4111-8111-111111111111';
const other = '22222222-2222-4222-8222-222222222222';
const png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
Map<String, dynamic> tracking({String state = 'FRESH', int lifetime = 90}) {
  final now = DateTime.now().toUtc();
  return {
    'state': state,
    'point': state == 'FRESH'
        ? {
            'driverId': id,
            'latitude': 6.1,
            'longitude': 1.2,
            'recordedAt': now.toIso8601String(),
            'expiresAt': now.add(Duration(seconds: lifetime)).toIso8601String(),
          }
        : null,
  };
}

http.Response ok(Object data) => http.Response(
  jsonEncode({'data': data}),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
AdminApiClient api(Future<http.Response> Function(http.Request) handler) =>
    AdminApiClient(
        baseUrl: 'https://core.test/api/v1',
        client: MockClient(handler),
      )
      ..accessToken = 'synthetic'
      ..permissions = {'dispatch.read'}
      ..kitchenScope.configure(const [
        AdminDashboardKitchen(id: id, name: 'A'),
        AdminDashboardKitchen(id: other, name: 'B'),
      ], role: 'ADMIN');
Widget page(AdminApiClient api) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      child: DispatchTrackingPanel(api: api, deliveryId: id),
    ),
  ),
);
void main() {
  testWidgets(
    'dispatch detail exposes real tracking and no map when GPS is unavailable at 320px',
    (tester) async {
      tester.view.physicalSize = const Size(320, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final client = api((r) async {
        if (r.url.path.endsWith('/tracking')) {
          return ok(tracking(state: 'UNAVAILABLE'));
        }
        if (r.url.path.endsWith('/jobs/$id')) {
          return ok({
            'delivery': {'id': id, 'status': 'ASSIGNED'},
          });
        }
        return ok([
          {
            'id': id,
            'orderId': other,
            'status': 'ASSIGNED',
            'driverId': id,
            'fee': 1000,
          },
        ]);
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OperationsPage(api: client, page: 7, role: 'ADMIN'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Consulter le dossier'));
      await tester.tap(find.text('Consulter le dossier'));
      await tester.pumpAndSettle();
      expect(find.text('Aucune position disponible'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  test(
    'strict tracking states never accept private points when unavailable',
    () {
      for (final state in [
        'INACTIVE',
        'NOT_AUTHORIZED',
        'UNAVAILABLE',
        'STALE',
      ]) {
        expect(DispatchTracking.parse(tracking(state: state)).position, isNull);
        expect(
          () => DispatchTracking.parse({
            'state': state,
            'point': {'latitude': 1},
          }),
          throwsFormatException,
        );
      }
      expect(
        () => DispatchTracking.parse({'state': 'NEW'}),
        throwsFormatException,
      );
    },
  );
  test('invalid coordinates, dates, TTL and image payloads fail closed', () {
    for (final value in [double.nan, 91]) {
      final data = tracking();
      (data['point'] as Map)['latitude'] = value;
      expect(() => DispatchTracking.parse(data), throwsFormatException);
    }
    expect(
      () => DispatchTracking.parse(tracking(lifetime: 91)),
      throwsFormatException,
    );
    final point = DispatchTracking.parse(tracking()).position!;
    expect(
      () => DispatchMapImage.parse({
        'imageDataUrl': 'https://external.test',
        'recordedAt': point.recordedAt.toIso8601String(),
        'expiresAt': point.expiresAt.toIso8601String(),
      }, point),
      throwsFormatException,
    );
    expect(
      () => DispatchMapImage.parse({
        'imageDataUrl': 'data:image/png;base64,SGVsbG8=',
        'recordedAt': point.recordedAt.toIso8601String(),
        'expiresAt': point.expiresAt.toIso8601String(),
      }, point),
      throwsFormatException,
    );
  });
  testWidgets('map is explicit, authorized and removed on consent withdrawal', (
    tester,
  ) async {
    var state = 'FRESH', maps = 0;
    final data = tracking();
    final p = data['point'] as Map;
    final client = api((r) async {
      if (r.url.path.endsWith('/map')) {
        maps++;
        return ok({
          'imageDataUrl': 'data:image/png;base64,$png',
          'recordedAt': p['recordedAt'],
          'expiresAt': p['expiresAt'],
        });
      }
      return ok(state == 'FRESH' ? data : tracking(state: state));
    });
    await tester.pumpWidget(page(client));
    await tester.pumpAndSettle();
    expect(maps, 0);
    expect(find.text('Position récente autorisée'), findsOneWidget);
    await tester.tap(find.text('Afficher la carte Mapbox'));
    await tester.pumpAndSettle();
    expect(maps, 1);
    expect(find.byType(Image), findsOneWidget);
    final provider = tester.widget<Image>(find.byType(Image)).image;
    state = 'NOT_AUTHORIZED';
    client.liveVersion.value++;
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsNothing);
    expect(find.text('Localisation non autorisée'), findsOneWidget);
    expect(PaintingBinding.instance.imageCache.containsKey(provider), false);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'expired point is hidden locally without another server response',
    (tester) async {
      var reads = 0;
      final blocked = Completer<http.Response>();
      final client = api(
        (_) async => ++reads == 1 ? ok(tracking(lifetime: 30)) : blocked.future,
      );
      await tester.pumpWidget(page(client));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsNothing);
      expect(find.text('Position expirée'), findsOneWidget);
      blocked.complete(ok(tracking(state: 'UNAVAILABLE')));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'session/kitchen switch drops a late map and disables the old mission',
    (tester) async {
      final delayed = Completer<http.Response>();
      final client = api(
        (r) async =>
            r.url.path.endsWith('/map') ? delayed.future : ok(tracking()),
      );
      await tester.pumpWidget(page(client));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Afficher la carte Mapbox'));
      await tester.pump();
      client.kitchenScope.select(other);
      delayed.complete(ok({}));
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsNothing);
      expect(find.textContaining('Le contexte a changé'), findsOneWidget);
      expect(
        tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
        isNull,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'missing Mapbox configuration is visible and never invents a map',
    (tester) async {
      final client = api(
        (r) async => r.url.path.endsWith('/map')
            ? http.Response(
                '{"error":{"message":"Mapbox non configuré sur le serveur."}}',
                503,
                headers: {'content-type': 'application/json; charset=utf-8'},
              )
            : ok(tracking()),
      );
      await tester.pumpWidget(page(client));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Afficher la carte Mapbox'));
      await tester.pumpAndSettle();
      expect(find.text('Mapbox non configuré sur le serveur.'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );
  test('permission is checked before HTTP', () async {
    var calls = 0;
    final client = api((_) async {
      calls++;
      return ok({});
    })..permissions = {};
    await expectLater(
      client.fetchDispatchTracking(id),
      throwsA(isA<AdminApiException>()),
    );
    expect(calls, 0);
  });
}

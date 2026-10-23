import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/core/payout_api.dart';
import 'package:miadounou_admin/features/finance/payouts_page.dart';

Map<String, dynamic> row() => {
  'id': 'payout-1',
  'driverId': 'driver-1',
  'amount': 1200,
  'version': 0,
  'status': 'REQUESTED',
  'reference': 'DEMANDE-1',
  'createdAt': '2026-10-18T10:00:00Z',
};
Map<String, dynamic> page({bool more = false, int number = 1}) => {
  'items': [row()],
  'total': more ? 21 : 1,
  'page': number,
  'hasMore': more,
};
Map<String, dynamic> detail() => {
  ...row(),
  'balance': {
    'earned': 4000,
    'requested': 1200,
    'approved': 0,
    'processing': 0,
    'reserved': 1200,
    'paid': 500,
    'available': 2300,
    'currency': 'XOF',
  },
};
http.Response ok(Object data) => http.Response(
  jsonEncode({'data': data}),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
AdminApiClient client(Future<http.Response> Function(http.Request) handler) =>
    AdminApiClient(
        baseUrl: 'https://core.test/api/v1',
        client: MockClient(handler),
      )
      ..accessToken = 'test'
      ..permissions = {'finance.read'};

void main() {
  test(
    'global payouts work without kitchens and never send a kitchen filter',
    () async {
      final api = client((request) async {
        expect(request.headers['authorization'], 'Bearer test');
        expect(request.url.queryParameters, {
          'page': '2',
          'limit': '20',
          'status': 'PROCESSING',
        });
        return ok(page(number: 2));
      });
      api.kitchenScope.configure([], role: 'ADMIN');
      expect((await api.payouts(page: 2, status: 'PROCESSING')).page, 2);
      await expectLater(
        api.get('/admin/finance', authenticated: true),
        throwsA(
          isA<AdminApiException>().having((e) => e.code, 'code', 'NO_KITCHEN'),
        ),
      );
    },
  );
  test('read permission denied before any HTTP request', () async {
    final api = client((_) async => throw StateError('must not request'))
      ..permissions = {};
    await expectLater(
      api.payouts(),
      throwsA(
        isA<AdminApiException>().having((e) => e.statusCode, 'status', 403),
      ),
    );
    await expectLater(api.payout('p'), throwsA(isA<AdminApiException>()));
  });
  test('invalid money and incomplete balances never become zero', () {
    expect(
      () => DriverPayout.fromJson({...row(), 'amount': 1.2}),
      throwsA(isA<AdminApiException>()),
    );
    final incomplete = detail();
    (incomplete['balance'] as Map).remove('available');
    expect(() => PayoutDetail(incomplete), throwsA(isA<AdminApiException>()));
    expect(
      () => DriverPayout.fromJson({...row(), 'status': 'NEW_STATUS'}),
      throwsA(isA<AdminApiException>()),
    );
  });
  testWidgets(
    'list navigates to real detail and separates reserved, paid and available',
    (tester) async {
      final calls = <String>[];
      final api = client((request) async {
        calls.add(request.url.path);
        return ok(request.url.path.endsWith('/payout-1') ? detail() : page());
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PayoutsPage(api: api)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('1 200 FCFA · Demandé'));
      await tester.pumpAndSettle();
      expect(find.text('Gains comptabilisés : 4 000 FCFA'), findsOneWidget);
      expect(find.text('Disponibles : 2 300 FCFA'), findsOneWidget);
      expect(find.text('Déjà payés : 500 FCFA'), findsOneWidget);
      expect(calls.last, '/api/v1/admin/finance/payouts/payout-1');
      api.sessionVersion.value++;
      await tester.pump();
      expect(find.text('Gains comptabilisés : 4 000 FCFA'), findsNothing);
    },
  );
  testWidgets(
    'late response after session change cannot restore private data',
    (tester) async {
      final pending = Completer<http.Response>();
      final api = client((_) => pending.future);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PayoutsPage(api: api)),
        ),
      );
      api.sessionVersion.value++;
      pending.complete(ok(page()));
      await tester.pumpAndSettle();
      expect(find.text('1 200 FCFA · Demandé'), findsNothing);
      expect(find.textContaining('La session a changé'), findsOneWidget);
    },
  );
  testWidgets('pagination uses server hasMore and filter starts at page one', (
    tester,
  ) async {
    final queries = <Map<String, String>>[];
    final api = client((request) async {
      queries.add(request.url.queryParameters);
      return ok(
        page(
          more: true,
          number: int.parse(request.url.queryParameters['page']!),
        ),
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PayoutsPage(api: api)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Suivant'));
    await tester.pumpAndSettle();
    expect(queries.last['page'], '2');
    await tester.tap(find.text('Tous les statuts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Payé').last);
    await tester.pumpAndSettle();
    expect(queries.last['page'], '1');
    expect(queries.last['status'], 'PAID');
  });
  testWidgets(
    'network error offers reload and empty results are explicit at mobile width',
    (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var first = true;
      final api = client((_) async {
        if (first) {
          first = false;
          throw http.ClientException('offline');
        }
        return ok({'items': [], 'total': 0, 'page': 1, 'hasMore': false});
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PayoutsPage(api: api)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('indisponible'), findsOneWidget);
      await tester.tap(find.text('Actualiser'));
      await tester.pumpAndSettle();
      expect(find.text('Aucun règlement pour ces filtres.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/dispatch/dispatch_labels.dart';
import 'package:miadounou_admin/features/shell/operations_page.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

class FakeSocket implements io.Socket {
  final handlers = <String, Function>{};
  bool closed = false;
  dynamic subscription;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
  @override
  Function() on(String event, Function(dynamic) handler) {
    handlers[event] = handler;
    return () => handlers.remove(event);
  }

  @override
  io.Socket connect() {
    handlers['connect']?.call(null);
    return this;
  }

  @override
  void emitWithAck(
    String event,
    dynamic data, {
    Function? ack,
    bool binary = false,
  }) => subscription = data;
  @override
  void dispose() => closed = true;
}

void main() {
  testWidgets(
    'la liste du dispatch se recharge sur orders.changed, regroupée, et libère l’abonnement',
    (tester) async {
      var loads = 0;
      final sockets = <FakeSocket>[];
      final api =
          AdminApiClient(
              baseUrl: 'http://localhost/api/v1',
              client: MockClient((r) async {
                if (r.url.path.endsWith('/admin/dispatch/jobs')) loads++;
                return http.Response(
                  jsonEncode({'data': <dynamic>[]}),
                  200,
                  headers: {'content-type': 'application/json'},
                );
              }),
            )
            ..accessToken = 'synthetic'
            ..permissions = {'dispatch.read', 'orders.read'}
            ..kitchenScope.configure(const [
              AdminDashboardKitchen(id: 'a', name: 'A'),
              AdminDashboardKitchen(id: 'b', name: 'B'),
            ], role: 'ADMIN')
            ..kitchenScope.select('a');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OperationsPage(
              api: api,
              page: 7,
              role: 'ADMIN',
              socketFactory: (_, _) {
                final s = FakeSocket();
                sockets.add(s);
                return s;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final initial = loads;
      expect(initial, greaterThan(0));
      final socket = sockets.single;
      expect(socket.subscription, {'kitchenId': 'a'});

      // Trois événements dans la même seconde : un seul rechargement.
      for (var i = 0; i < 3; i++) {
        socket.handlers['orders.changed']!({'kitchenId': 'a'});
      }
      await tester.pump(const Duration(milliseconds: 900));
      expect(loads, initial);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(loads, initial + 1);

      // Autre cuisine : ignoré.
      socket.handlers['orders.changed']!({'kitchenId': 'b'});
      await tester.pump(const Duration(seconds: 2));
      expect(loads, initial + 1);

      await tester.pumpWidget(const SizedBox());
      expect(socket.closed, isTrue);
    },
  );

  Future<
    ({
      AdminApiClient api,
      FakeSocket Function() socket,
      int Function() loads,
      void Function(Completer<void>?) gate,
    })
  >
  mount(WidgetTester tester, {bool fail = false}) async {
    var loads = 0;
    Completer<void>? gate;
    FakeSocket? socket;
    final api =
        AdminApiClient(
            baseUrl: 'http://localhost/api/v1',
            client: MockClient((r) async {
              if (!r.url.path.endsWith('/admin/dispatch/jobs')) {
                return http.Response(
                  '{"data":[]}',
                  200,
                  headers: {'content-type': 'application/json'},
                );
              }
              loads++;
              await gate?.future;
              if (fail && loads > 1) return http.Response('{}', 500);
              return http.Response(
                jsonEncode({
                  'data': [
                    {
                      'id': 'job1',
                      'orderId': 'commande-visible',
                      'status': 'UNASSIGNED',
                    },
                  ],
                }),
                200,
                headers: {'content-type': 'application/json'},
              );
            }),
          )
          ..accessToken = 'synthetic'
          ..permissions = {'dispatch.read', 'orders.read'}
          ..kitchenScope.configure(const [
            AdminDashboardKitchen(id: 'a', name: 'A'),
          ], role: 'ADMIN');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OperationsPage(
            api: api,
            page: 7,
            role: 'ADMIN',
            socketFactory: (_, _) => socket = FakeSocket(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (
      api: api,
      socket: () => socket!,
      loads: () => loads,
      gate: (c) => gate = c,
    );
  }

  testWidgets(
    'un rechargement en direct garde la liste à l’écran, même en cas d’échec',
    (tester) async {
      final h = await mount(tester, fail: true);
      expect(find.textContaining('commande-visible'), findsWidgets);
      final gate = Completer<void>();
      h.gate(gate);
      h.socket().handlers['orders.changed']!({'kitchenId': 'a'});
      await tester.pump(const Duration(milliseconds: 1100));
      expect(h.loads(), 2);
      // Pendant le rechargement : ni spinner ni liste vide.
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.textContaining('commande-visible'), findsWidgets);
      gate.complete();
      await tester.pumpAndSettle();
      // Après un échec : les lignes restent.
      expect(find.textContaining('commande-visible'), findsWidgets);
    },
  );

  testWidgets(
    'un événement reçu pendant un chargement déclenche un rechargement après',
    (tester) async {
      final h = await mount(tester);
      final gate = Completer<void>();
      h.gate(gate);
      final before = h.loads();
      await tester.tap(find.byTooltip('Actualiser'));
      await tester.pump();
      expect(h.loads(), before + 1);
      h.socket().handlers['orders.changed']!({'kitchenId': 'a'});
      await tester.pump(const Duration(milliseconds: 1100));
      expect(h.loads(), before + 1);
      h.gate(null);
      gate.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1100));
      await tester.pumpAndSettle();
      expect(h.loads(), before + 2);
      await tester.pump(const Duration(seconds: 3));
      expect(h.loads(), before + 2);
    },
  );

  test('libellés des raisons de candidat et des motifs d’échec', () {
    expect(
      candidateReason({
        'reasons': ['NOT_AVAILABLE', 'CASH_LIMIT'],
      }),
      " · indisponible, trop d'espèces à remettre",
    );
    expect(
      candidateReason({
        'reasons': ['STALE_PRESENCE'],
      }),
      ' · inactif depuis trop longtemps',
    );
    expect(dispatchLabel('CUSTOMER_UNREACHABLE'), 'Client injoignable');
    expect(dispatchLabel('ADDRESS_ISSUE'), 'Adresse introuvable');
    expect(dispatchLabel('DAMAGED_ORDER'), 'Commande abîmée');
    expect(dispatchLabel('OTHER'), 'Autre');
  });

  testWidgets(
    'le rafraîchissement périodique garde la liste à l’écran, sans spinner',
    (tester) async {
      final h = await mount(tester);
      final gate = Completer<void>();
      h.gate(gate);
      h.api.liveVersion.value++;
      await tester.pump();
      expect(h.loads(), 2);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.textContaining('commande-visible'), findsWidgets);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('commande-visible'), findsWidgets);
    },
  );
}

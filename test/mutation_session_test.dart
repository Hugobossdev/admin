import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/features/shell/mutation_recovery.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';

import 'support/mutation_backend.dart';

http.Response ok(dynamic data) => http.Response(
  jsonEncode({'data': data}),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
AdminApiClient apiFor(
  Future<http.Response> Function(http.Request) handler, {
  Duration timeout = const Duration(seconds: 20),
}) =>
    AdminApiClient(
        baseUrl: 'https://api.example.test/api/v1',
        client: MockClient(handler),
        requestTimeout: timeout,
      )
      ..accessToken = 'access'
      ..refreshToken = 'refresh'
      ..kitchenScope.configure(const [
        AdminDashboardKitchen(id: 'kitchen-test', name: 'Test'),
      ], role: 'ADMIN');

void main() {
  test('lost KDS update response recovers its versioned receipt without a second effect', () async {
    var effects = 0;
    final backend = MutationBackend((r) async {
      effects++;
      expect(r.url.path.endsWith('/update'), true);
      expect(jsonDecode(r.body)['expectedVersion'], 3);
      return ok({'version': 4});
    })..loseResponse = true;
    final api = apiFor(backend.call);
    final result = await api.updateKdsTicket('ticket', {
      'action': 'LINE',
      'expectedVersion': 3,
      'lineIndex': 0,
      'station': 'Chaud',
      'state': 'DONE',
    });
    expect(result['version'], 4);
    expect(effects, 1);
  });
  test(
    'lost committed response reads receipt and performs one refund',
    () async {
      var effects = 0;
      final backend = MutationBackend((r) async {
        effects++;
        return ok({'amount': 1000});
      })..loseResponse = true;
      final api = apiFor(backend.call);
      expect(await api.refundOrder('order', amount: 1000, reason: 'audit'), {
        'amount': 1000,
      });
      expect(effects, 1);
      expect(backend.events.where((e) => e.endsWith('/execute')), hasLength(1));
      final execute = backend.events.indexWhere((e) => e.endsWith('/execute'));
      expect(backend.events[execute - 1].startsWith('GET'), true);
    },
  );
  test('unknown retry retains UUID and frozen payload; a changed draft is rejected', () async {
    var effects = 0;
    final backend = MutationBackend((r) async {
      effects++;
      return ok({});
    })..unavailable = true;
    final api = apiFor(backend.call);
    await expectLater(
      api.refundOrder('order', amount: 1000, reason: 'audit'),
      throwsA(isA<AdminApiException>()),
    );
    final key = backend.rows.keys.single;
    await expectLater(
      api.refundOrder('order', amount: 2000, reason: 'audit'),
      throwsA(isA<AdminApiException>()),
    );
    expect(backend.rows.keys.single, key);
    backend.unavailable = false;
    await api.refundOrder('order', amount: 1000, reason: 'audit');
    expect(effects, 1);
    expect(api.mutations.error, isNull);
  });
  test(
    'reload restores server intent and resumes with one original UUID',
    () async {
      var effects = 0;
      final backend = MutationBackend((r) async {
        effects++;
        return ok({});
      })..unavailable = true;
      final api = apiFor(backend.call);
      await expectLater(
        api.cancelOrder('order', 'audit'),
        throwsA(isA<AdminApiException>()),
      );
      final original = backend.rows.keys.single;
      final reloaded = apiFor(backend.call);
      await reloaded.mutations.load();
      expect(reloaded.mutations.items.single.key, original);
      backend.unavailable = false;
      await reloaded.mutations.recover(reloaded.mutations.items.single);
      expect(effects, 1);
    },
  );
  test('double click shares one intent and one effect', () async {
    final gate = Completer<void>();
    var effects = 0;
    final backend = MutationBackend((r) async {
      await gate.future;
      effects++;
      return ok({});
    });
    final api = apiFor(backend.call);
    final first = api.cancelOrder('order', 'audit');
    final second = api.cancelOrder('order', 'audit');
    expect(identical(first, second), true);
    gate.complete();
    await Future.wait([first, second]);
    expect(effects, 1);
  });
  test('payload snapshots cannot be changed by caller or a getter', () {
    final payload = <String, dynamic>{
      'nested': {'amount': 10},
    };
    final intent = AdminMutationIntent(
      key: 'key',
      operation: 'op',
      resourceId: 'resource',
      kitchenId: 'kitchen',
      payload: payload,
      state: 'PREPARED',
    );
    (payload['nested'] as Map)['amount'] = 20;
    (intent.payload['nested'] as Map)['amount'] = 30;
    expect(intent.payload['nested']['amount'], 10);
  });
  test(
    'logout exits locally before timeout and remote failure is contained',
    () async {
      final gate = Completer<http.Response>();
      final api = apiFor(
        (r) => gate.future,
        timeout: const Duration(milliseconds: 30),
      );
      final session = AdminSessionController(api)
        ..state = AdminSessionState.authenticated;
      final leaving = session.signOut();
      expect(api.accessToken, isNull);
      expect(api.refreshToken, isNull);
      expect(session.state, AdminSessionState.signedOut);
      await leaving;
      expect(session.state, AdminSessionState.signedOut);
      session.dispose();
      gate.complete(ok({}));
    },
  );
  test('parallel and late 401 responses share one refresh; replay preserves key and payload', () async {
    var refreshes = 0;
    final late = Completer<http.Response>();
    var oldCalls = 0;
    final bodies = <String>[];
    final api = apiFor((r) async {
      if (r.url.path.endsWith('/auth/refresh')) {
        refreshes++;
        await Future<void>.delayed(const Duration(milliseconds: 10));
        return ok({'accessToken': 'new', 'refreshToken': 'new-refresh'});
      }
      bodies.add(r.body);
      if (r.headers['authorization'] == 'Bearer access') {
        oldCalls++;
        if (oldCalls == 2) return late.future;
        return http.Response('{}', 401);
      }
      return ok({});
    });
    final body = <String, dynamic>{'reason': 'original'};
    final first = api.post(
      '/admin/orders/order/cancel',
      authenticated: true,
      body: body,
      idempotencyKey: 'stable',
    );
    final second = api.get('/admin/orders', authenticated: true);
    body['reason'] = 'changed';
    await first;
    late.complete(http.Response('{}', 401));
    await second;
    expect(refreshes, 1);
    expect(bodies.where((b) => b.contains('changed')), isEmpty);
    expect(api.accessToken, 'new');
  });
  test(
    'refresh rejection or uncertainty ends the session without looping',
    () async {
      for (final status in [401, 503]) {
        var refreshes = 0;
        final api = apiFor((r) async {
          if (r.url.path.endsWith('/auth/refresh')) {
            refreshes++;
            return http.Response('{}', status);
          }
          return http.Response('{}', 401);
        });
        final session = AdminSessionController(api)
          ..state = AdminSessionState.authenticated;
        await expectLater(
          api.get('/admin/orders', authenticated: true),
          throwsA(isA<AdminApiException>()),
        );
        expect(refreshes, 1);
        expect(api.accessToken, isNull);
        expect(session.state, AdminSessionState.signedOut);
        session.dispose();
      }
    },
  );
  test(
    'normal 403 429 503 keep the session; network wait is bounded',
    () async {
      for (final status in [403, 429, 503]) {
        final api = apiFor((r) async => http.Response('{}', status));
        await expectLater(
          api.get('/admin/orders', authenticated: true),
          throwsA(isA<AdminApiException>()),
        );
        expect(api.accessToken, 'access');
      }
      final gate = Completer<http.Response>();
      final api = apiFor(
        (r) => gate.future,
        timeout: const Duration(milliseconds: 20),
      );
      await expectLater(
        api.get('/admin/orders', authenticated: true),
        throwsA(
          isA<AdminApiException>().having(
            (e) => e.code,
            'code',
            'NETWORK_TIMEOUT',
          ),
        ),
      );
      gate.complete(ok({}));
    },
  );
  test('late refresh cannot resurrect tokens after local logout', () async {
    final gate = Completer<http.Response>();
    final started = Completer<void>();
    final api = apiFor((r) async {
      if (r.url.path.endsWith('/auth/refresh')) {
        started.complete();
        return gate.future;
      }
      if (r.url.path.endsWith('/auth/logout')) return ok({});
      return http.Response('{}', 401);
    });
    final request = api.get('/admin/orders', authenticated: true);
    final rejected = expectLater(request, throwsA(isA<AdminApiException>()));
    await started.future;
    await api.logout();
    gate.complete(ok({'accessToken': 'late', 'refreshToken': 'late'}));
    await rejected;
    expect(api.accessToken, isNull);
  });
  test('late remote logout cannot erase a newer login', () async {
    final gate = Completer<http.Response>();
    final api = apiFor((r) async {
      if (r.url.path.endsWith('/auth/logout')) return gate.future;
      return ok({'accessToken': 'new-login', 'refreshToken': 'new-refresh'});
    });
    final old = api.logout();
    final rejected = expectLater(old, throwsA(isA<AdminApiException>()));
    await api.login(
      email: 'admin@example.test',
      password: 'password',
      totp: '123456',
    );
    gate.complete(http.Response('{}', 503));
    await rejected;
    expect(api.accessToken, 'new-login');
    expect(api.refreshToken, 'new-refresh');
  });
  testWidgets(
    'recovery displays frozen amount and resumes one recorded operation',
    (tester) async {
      var effects = 0;
      final backend = MutationBackend((r) async {
        effects++;
        return ok({});
      })..unavailable = true;
      final api = apiFor(backend.call);
      await expectLater(
        api.refundOrder('order', amount: 1000, reason: 'article manquant'),
        throwsA(isA<AdminApiException>()),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: MutationRecoveryButton(api: api)),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('mutation-recovery')));
      await tester.pumpAndSettle();
      expect(find.text('Montant : 1000 XOF'), findsOneWidget);
      expect(find.text('Motif : article manquant'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      backend.unavailable = false;
      await tester.tap(find.text('Reprendre la même opération'));
      await tester.pumpAndSettle();
      expect(effects, 1);
      expect(
        find.text('Aucune opération à reprendre dans ce périmètre.'),
        findsOneWidget,
      );
    },
  );
  testWidgets(
    'global recovery permits checking but disables mutation actions',
    (tester) async {
      final backend = MutationBackend((r) async => ok({}));
      final api = apiFor(backend.call);
      await api.post(
        '/admin/mutation-intents',
        authenticated: true,
        body: {
          'key': 'intent',
          'operation': 'order.cancel',
          'resourceId': 'order',
          'kitchenId': 'kitchen-test',
          'payload': {'reason': 'audit'},
        },
      );
      api.kitchenScope.select(null);
      await api.mutations.load();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: MutationRecoveryButton(api: api)),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('mutation-recovery')));
      await tester.pumpAndSettle();
      final resume = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Reprendre la même opération'),
      );
      final abandon = tester.widget<TextButton>(
        find.widgetWithText(TextButton, 'Abandonner avant démarrage'),
      );
      expect(resume.onPressed, isNull);
      expect(abandon.onPressed, isNull);
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Vérifier'),
            )
            .onPressed,
        isNotNull,
      );
    },
  );
}

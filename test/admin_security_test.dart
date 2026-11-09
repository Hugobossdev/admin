import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/core/admin_security_api.dart';
import 'package:miadounou_admin/features/identity/enrollment.dart';
import 'package:miadounou_admin/features/identity/security_settings.dart';
import 'package:miadounou_admin/features/identity/staff_access_dialog.dart';

const member = '11111111-1111-4111-8111-111111111111';
final invite = '$member.${'a' * 64}';
final claim = '$member.${'b' * 64}';
const seed = 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ';
final deadline = DateTime.now()
    .add(const Duration(minutes: 15))
    .toUtc()
    .toIso8601String();
Map<String, dynamic> challengeJson() => {
  'token': claim,
  'secret': seed,
  'email': 'membre@example.test',
  'expiresAt': deadline,
};
http.Response reply(dynamic data, {int status = 200}) => http.Response(
  jsonEncode(
    status < 400
        ? {'data': data}
        : {
            'error': {'code': 'TEST', 'message': 'Indisponible'},
          },
  ),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
AdminApiClient client(Future<http.Response> Function(http.Request) send) =>
    AdminApiClient(
      baseUrl: 'https://api.example.test/api/v1',
      client: MockClient(send),
    );
Future<void> enter(WidgetTester tester, String label, String text) async {
  final target = find.widgetWithText(TextFormField, label);
  await tester.ensureVisible(target);
  await tester.enterText(target, text);
}

Future<void> press(WidgetTester tester, String label) async {
  final f = find.text(label).last;
  await tester.ensureVisible(f);
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> host(WidgetTester tester, Widget widget) =>
    tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));

void main() {
  test('public enrollment credentials never use a session header, including global kitchen context', () async {
    final requests = <http.Request>[];
    final api = client((r) async {
      requests.add(r);
      return reply(challengeJson());
    })..accessToken = 'synthetic';
    api.kitchenScope.configure(const [
      AdminDashboardKitchen(id: member, name: 'Cuisine'),
    ], role: 'ADMIN');
    api.kitchenScope.select(null);
    final result = await api.openEnrollment('membre@example.test', invite);
    expect(result.secret, seed);
    expect(requests.single.headers.containsKey('Authorization'), isFalse);
    expect(
      requests.single.url.queryParameters.containsKey('kitchenId'),
      isFalse,
    );
    expect(
      () => AdminSecurityState.fromJson({
        'mfaConfigured': 'true',
        'recoveryPending': false,
      }),
      throwsA(isA<AdminApiException>()),
    );
  });
  testWidgets(
    'activation validates input and replays only the frozen confirmation after an uncertain result',
    (tester) async {
      final confirmations = <String>[];
      final api = client((r) async {
        if (r.url.path.endsWith('/open')) return reply(challengeJson());
        confirmations.add(r.body);
        return confirmations.length == 1
            ? reply({}, status: 503)
            : reply({'enrolled': true});
      });
      await host(tester, AdminEnrollmentPage(api: api));
      await press(tester, 'Ouvrir le code');
      expect(confirmations, isEmpty);
      await enter(tester, 'Email du membre', 'membre@example.test');
      await enter(tester, 'Code de remise', invite);
      await press(tester, 'Ouvrir le code');
      expect(find.text(seed), findsOneWidget);
      await enter(tester, 'Nouveau mot de passe', 'synthetic password 1');
      await enter(tester, 'Confirmer le mot de passe', 'different password 1');
      await enter(tester, 'Code du nouveau MFA', '123456');
      await press(tester, 'Valider mon accès');
      expect(find.textContaining('identiques'), findsOneWidget);
      expect(confirmations, isEmpty);
      await enter(tester, 'Confirmer le mot de passe', 'synthetic password 1');
      await press(tester, 'Valider mon accès');
      expect(find.textContaining('Confirmation incertaine'), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(
              find.widgetWithText(TextFormField, 'Nouveau mot de passe'),
            )
            .enabled,
        isFalse,
      );
      await press(tester, 'Vérifier la validation');
      expect(confirmations, hasLength(2));
      expect(confirmations[0], confirmations[1]);
      expect(find.text('Accès configuré'), findsOneWidget);
      expect(find.text(seed), findsNothing);
    },
  );
  testWidgets('lost invitation opening is never silently retried', (
    tester,
  ) async {
    var calls = 0;
    final api = client((_) async {
      calls++;
      return reply({}, status: 503);
    });
    await host(tester, AdminEnrollmentPage(api: api));
    await enter(tester, 'Email du membre', 'membre@example.test');
    await enter(tester, 'Code de remise', invite);
    await press(tester, 'Ouvrir le code');
    expect(calls, 1);
    expect(find.textContaining('demande un nouveau code'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Ouvrir le code'),
          )
          .onPressed,
      isNull,
    );
  });
  testWidgets(
    'manual issuance requires verification and exposes only the invitation once returned',
    (tester) async {
      var issued = 0;
      Map<String, dynamic>? sent;
      final api =
          client((r) async {
              if (r.method == 'GET') {
                return reply({
                  'mfaConfigured': false,
                  'recoveryPending': false,
                  'enrollment': null,
                });
              }
              issued++;
              sent = jsonDecode(r.body);
              return reply({
                'token': invite,
                'expiresAt': deadline,
                'delivery': 'MANUAL',
              });
            })
            ..accessToken = 'synthetic'
            ..permissions = {'iam.manage'};
      await host(
        tester,
        StaffAccessDialog(api: api, memberId: member, name: 'Membre'),
      );
      await tester.pumpAndSettle();
      await enter(tester, 'Motif', 'Identité vérifiée');
      await enter(tester, 'Ton mot de passe', 'synthetic password 1');
      await enter(tester, 'Ton code MFA actuel', '123456');
      await press(tester, 'Émettre un code');
      expect(issued, 0);
      await tester.ensureVisible(find.byType(CheckboxListTile));
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await press(tester, 'Émettre un code');
      expect(issued, 1);
      expect(sent!['identityVerified'], isTrue);
      expect(sent!['recover'], isFalse);
      expect(find.textContaining('Aucun message'), findsOneWidget);
      expect(find.text(invite), findsOneWidget);
      expect(find.text(seed), findsNothing);
    },
  );
  testWidgets(
    'sessions revoke only the selected session and reread server state',
    (tester) async {
      final deleted = <String>[];
      var lists = 0;
      final api = client((r) async {
        if (r.url.path.endsWith('/security')) {
          return reply({
            'mfaConfigured': true,
            'recoveryPending': false,
            'enrollment': null,
          });
        }
        if (r.method == 'DELETE') {
          deleted.add(r.url.path);
          return reply({'success': true});
        }
        lists++;
        return reply([
          {
            'id': 'current',
            'createdAt': deadline,
            'updatedAt': deadline,
            'expiresAt': deadline,
            'current': true,
          },
          if (deleted.isEmpty)
            {
              'id': 'other',
              'createdAt': deadline,
              'updatedAt': deadline,
              'expiresAt': deadline,
              'current': false,
            },
        ]);
      })..accessToken = 'synthetic';
      await host(
        tester,
        SingleChildScrollView(child: AdminSecuritySettings(api: api)),
      );
      await tester.pumpAndSettle();
      await press(tester, 'Révoquer cette session');
      await press(tester, 'Révoquer');
      expect(deleted, ['/api/v1/auth/sessions/other']);
      expect(lists, 2);
      expect(find.text('Autre session'), findsNothing);
      expect(find.text('Session actuelle'), findsOneWidget);
    },
  );
  testWidgets('session invalidation erases an unfinished MFA challenge', (
    tester,
  ) async {
    final api = client((_) async => reply({'success': true}))
      ..accessToken = 'synthetic';
    await host(
      tester,
      AdminEnrollmentPage(
        api: api,
        challenge: AdminEnrollmentChallenge.fromJson(challengeJson()),
      ),
    );
    expect(find.text(seed), findsOneWidget);
    await api.logout();
    await tester.pumpAndSettle();
    expect(find.text(seed), findsNothing);
    expect(find.textContaining('La session a changé'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('double click does not open an invitation twice', (tester) async {
    final response = Completer<http.Response>();
    var calls = 0;
    final api = client((_) {
      calls++;
      return response.future;
    });
    await host(tester, AdminEnrollmentPage(api: api));
    await enter(tester, 'Email du membre', 'membre@example.test');
    await enter(tester, 'Code de remise', invite);
    await tester.tap(find.text('Ouvrir le code'));
    await tester.tap(find.text('Ouvrir le code'));
    await tester.pump();
    expect(calls, 1);
    response.complete(reply(challengeJson()));
    await tester.pumpAndSettle();
    expect(find.text(seed), findsOneWidget);
  });
}

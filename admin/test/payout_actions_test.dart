import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/core/payout_api.dart';
import 'package:miadounou_admin/core/payout_actions.dart';
import 'package:miadounou_admin/core/payout_proofs.dart';
import 'package:miadounou_admin/core/proof_file.dart';
import 'package:miadounou_admin/core/proof_selection.dart';
import 'package:miadounou_admin/features/finance/payout_action_panel.dart';
import 'package:miadounou_admin/features/finance/payout_proof_viewer.dart';

Map<String, dynamic> row({String status = 'REQUESTED', int version = 0}) => {
  'id': 'p1',
  'driverId': 'd1',
  'amount': 1200,
  'version': version,
  'status': status,
  'reference': 'REQ-1',
  'createdAt': '2026-10-17T00:00:00Z',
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
      ..recoveryActorId = 'actor-1'
      ..permissions = {'finance.read', 'finance.payout'};
final file = ProofFile(
  'preuve.pdf',
  'application/pdf',
  Uint8List.fromList([37, 80, 68, 70, 45]),
);

void main() {
  testWidgets(
    'expired native selection unfreezes the form without upload or payment',
    (tester) async {
      var calls = 0;
      final api = client((request) async {
        calls++;
        return ok({});
      });
      ProofSelection<ProofFile>? selection;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: PayoutActionPanel(
                api: api,
                payout: DriverPayout.fromJson(
                  row(status: 'PROCESSING', version: 2),
                ),
                onChanged: () async {},
                pick: () {
                  selection = ProofSelection<ProofFile>(
                    read: () async => file,
                    cleanup: () {},
                  );
                  return selection!.future;
                },
                put: (_, _) async {
                  fail('Must not upload');
                },
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Action'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enregistrer le paiement effectué').last);
      await tester.pumpAndSettle();
      final deposit = find.text(
        'Déposer le justificatif (PDF, PNG, JPEG · 5 Mio max.)',
      );
      await tester.ensureVisible(deposit);
      await tester.tap(deposit);
      await tester.pump();
      expect(find.text('Sélection du justificatif…'), findsOneWidget);
      await tester.pump(const Duration(minutes: 2));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('La sélection du justificatif a expiré'),
        findsOneWidget,
      );
      expect(find.text('Sélection du justificatif…'), findsNothing);
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(
                OutlinedButton,
                'Déposer le justificatif (PDF, PNG, JPEG · 5 Mio max.)',
              ),
            )
            .onPressed,
        isNotNull,
      );
      await selection!.changed();
      expect(calls, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  test('conflicting old version reconciles against newer server state without another POST', () async {
    var posts = 0;
    final api = client((request) async {
      if (request.method == 'POST') {
        posts++;
        return http.Response('{}', 409);
      }
      if (request.url.path.contains('/receipts/')) {
        return http.Response('{}', 404);
      }
      return ok(row(status: 'APPROVED', version: 1));
    });
    final store = PayoutActions(api);
    await expectLater(
      store.submit(DriverPayout.fromJson(row()), 'approve', 'Validé'),
      throwsA(isA<AdminApiException>()),
    );
    expect(await store.recover('p1', retry: true), true);
    expect(posts, 1);
    expect(store.pendingIds, isEmpty);
    store.dispose();
  });
  test(
    'old uncertain journal is never replayed past the safe retention period',
    () async {
      final api = client((request) async {
        expect(request.method, 'GET');
        return request.url.path.contains('/receipts/')
            ? http.Response('{}', 404)
            : ok(row());
      });
      final journal = jsonEncode([
        {
          'id': 'p1',
          'key': '11111111-1111-4111-8111-111111111111',
          'body': {
            'action': 'approve',
            'reason': 'Validé',
            'expectedVersion': 0,
          },
          'createdAt': DateTime.now()
              .subtract(const Duration(days: 7))
              .toIso8601String(),
        },
      ]);
      final store = PayoutActions(api, read: (_) => journal, write: (_, _) {});
      await expectLater(
        store.recover('p1', retry: true),
        throwsA(
          isA<AdminApiException>().having(
            (e) => e.code,
            'code',
            'RECOVERY_EXPIRED',
          ),
        ),
      );
      expect(store.pending('p1'), isNotNull);
      store.dispose();
    },
  );
  testWidgets(
    'proof verification can be retried without a second upload at 320 pixels',
    (tester) async {
      tester.view.physicalSize = const Size(320, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var uploads = 0, completes = 0;
      final api = client((request) async {
        if (request.url.path.endsWith('upload-url')) {
          uploads++;
          return ok({
            'fileId': 'f1',
            'method': 'PUT',
            'headers': {'Content-Type': file.mimeType},
            'uploadUrl': 'https://storage.test/p',
            'expiresIn': 300,
          });
        }
        completes++;
        return completes == 1
            ? http.Response('{}', 503)
            : ok({
                'id': 'f1',
                'kind': 'PAYOUT_PROOF',
                'verifiedAt': DateTime.now().toUtc().toIso8601String(),
              });
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: PayoutActionPanel(
                api: api,
                payout: DriverPayout.fromJson(
                  row(status: 'PROCESSING', version: 2),
                ),
                onChanged: () async {},
                pick: () async => file,
                put: (_, _) async {},
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Action'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enregistrer le paiement effectué').last);
      await tester.pumpAndSettle();
      final deposit = find.text(
        'Déposer le justificatif (PDF, PNG, JPEG · 5 Mio max.)',
      );
      await tester.ensureVisible(deposit);
      await tester.tap(deposit);
      await tester.pumpAndSettle();
      final retry = find.text('Réessayer la vérification du justificatif');
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(uploads, 1);
      expect(completes, 2);
      expect(find.text('Justificatif vérifié : preuve.pdf'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  test('lost response freezes immutable request and replay reuses exact key and body', () async {
    final requests = <http.Request>[];
    var first = true;
    String? saved;
    final api = client((request) async {
      requests.add(request);
      if (request.method == 'GET') {
        return request.url.path.contains('/receipts/')
            ? http.Response('{}', 404)
            : ok(row());
      }
      if (first) {
        first = false;
        throw http.ClientException('lost');
      }
      return ok(row(status: 'APPROVED', version: 1));
    });
    final store = PayoutActions(
      api,
      read: (_) => saved,
      write: (_, value) => saved = value,
    );
    await expectLater(
      store.submit(
        DriverPayout.fromJson(row()),
        'approve',
        'Contrôle effectué',
      ),
      throwsA(anything),
    );
    final pending = store.pending('p1')!;
    final changed = pending.body..['reason'] = 'changed';
    expect(changed['reason'], 'changed');
    expect(pending.body['reason'], 'Contrôle effectué');
    await expectLater(
      store.submit(DriverPayout.fromJson(row()), 'reject', 'Autre motif'),
      throwsA(isA<AdminApiException>()),
    );
    expect(await store.recover('p1', retry: true), true);
    final posts = requests.where((r) => r.method == 'POST').toList();
    expect(posts.length, 2);
    expect(posts.first.body, posts.last.body);
    expect(
      posts.first.headers['Idempotency-Key'],
      posts.last.headers['Idempotency-Key'],
    );
    expect(jsonDecode(saved!), isEmpty);
    store.dispose();
  });
  test('recreated store restores same account journal, reads receipt without resubmitting', () async {
    final disk = <String, String>{};
    var posts = 0;
    final api = client((request) async {
      if (request.method == 'POST') {
        posts++;
        throw http.ClientException('lost');
      }
      return ok(row(status: 'APPROVED', version: 1));
    });
    var store = PayoutActions(
      api,
      read: (key) => disk[key],
      write: (key, value) => disk[key] = value,
    );
    await expectLater(
      store.submit(DriverPayout.fromJson(row()), 'approve', 'Validé'),
      throwsA(anything),
    );
    final key = store.pending('p1')!.key;
    store.dispose();
    store = PayoutActions(
      api,
      read: (key) => disk[key],
      write: (key, value) => disk[key] = value,
    );
    expect(store.pending('p1')!.key, key);
    expect(await store.recover('p1'), true);
    expect(posts, 1);
    api.sessionVersion.value++;
    api.recoveryActorId = 'actor-2';
    expect(store.pendingIds, isEmpty);
    store.dispose();
  });
  test('journal failure prevents financial HTTP and corrupt journal blocks new action', () async {
    final api = client((_) async => throw StateError('must not send'));
    final failed = PayoutActions(
      api,
      read: (_) => null,
      write: (_, _) => throw StateError('quota'),
    );
    await expectLater(
      failed.submit(DriverPayout.fromJson(row()), 'approve', 'Validé'),
      throwsA(isA<AdminApiException>()),
    );
    expect(failed.pending('p1'), isNotNull);
    failed.dispose();
    final corrupt = PayoutActions(api, read: (_) => '{bad', write: (_, _) {});
    await expectLater(
      corrupt.submit(DriverPayout.fromJson(row()), 'approve', 'Validé'),
      throwsA(isA<AdminApiException>()),
    );
    expect(corrupt.journalError, isNotNull);
    corrupt.dispose();
  });
  test('late success after session change does not restore state; invalid transitions never send', () async {
    final pending = Completer<http.Response>();
    final api = client((_) => pending.future);
    final store = PayoutActions(api);
    await expectLater(
      store.submit(
        DriverPayout.fromJson(row(status: 'PROCESSING')),
        'reject',
        'Refusé',
      ),
      throwsA(isA<AdminApiException>()),
    );
    final work = store.submit(
      DriverPayout.fromJson(row()),
      'approve',
      'Validé',
    );
    api.sessionVersion.value++;
    pending.complete(ok(row(status: 'APPROVED', version: 1)));
    await work;
    expect(store.pendingIds, isEmpty);
    store.dispose();
  });
  test(
    'proof validates file and upload access; PUT carries no API credentials',
    () async {
      var calls = 0;
      final api = client((request) async {
        calls++;
        expect(request.headers['authorization'], 'Bearer test');
        return ok({
          'fileId': 'f1',
          'method': 'PUT',
          'headers': {'Content-Type': file.mimeType},
          'uploadUrl': 'https://storage.test/proof?signature=synthetic',
          'expiresIn': 300,
        });
      });
      await expectLater(
        api.preparePayoutProof(
          'p1',
          ProofFile('bad.exe', 'application/x-msdownload', Uint8List(1)),
        ),
        throwsFormatException,
      );
      expect(calls, 0);
      final upload = await api.preparePayoutProof('p1', file);
      final storage = MockClient((request) async {
        expect(request.method, 'PUT');
        expect(
          request.headers.keys.any(
            (key) => key.toLowerCase() == 'authorization',
          ),
          false,
        );
        expect(request.headers['content-type'], 'application/pdf');
        expect(request.bodyBytes, file.bytes);
        expect(request.followRedirects, false);
        return http.Response('', 200);
      });
      await putPayoutProof(upload, file, client: storage);
      await expectLater(
        putPayoutProof(
          PayoutProofUpload(
            'f1',
            upload.uri,
            file.mimeType,
            DateTime.now().subtract(const Duration(seconds: 1)),
          ),
          file,
          client: storage,
        ),
        throwsA(isA<AdminApiException>()),
      );
    },
  );
  test('read only cannot upload/verify/read proof; unsafe links and incomplete proof rejected', () async {
    final denied = client((_) async => throw StateError('must not request'))
      ..permissions = {'finance.read'};
    await expectLater(
      denied.preparePayoutProof('p1', file),
      throwsA(isA<AdminApiException>()),
    );
    await expectLater(
      denied.completePayoutProof('p1', 'f1'),
      throwsA(isA<AdminApiException>()),
    );
    await expectLater(
      denied.payoutProofLink('p1', 'f1'),
      throwsA(isA<AdminApiException>()),
    );
    final bad = client(
      (_) async => ok({'url': 'javascript:alert(1)', 'expiresIn': 120}),
    );
    await expectLater(
      bad.payoutProofLink('p1', 'f1'),
      throwsA(isA<AdminApiException>()),
    );
    await expectLater(
      bad.completePayoutProof('p1', 'f1'),
      throwsA(isA<AdminApiException>()),
    );
    final unsafe = client(
      (_) async => ok({
        'fileId': 'f1',
        'method': 'PUT',
        'headers': {'Content-Type': file.mimeType},
        'uploadUrl': 'http://storage.test/proof',
        'expiresIn': 300,
      }),
    );
    await expectLater(
      unsafe.preparePayoutProof('p1', file),
      throwsA(isA<AdminApiException>()),
    );
  });
  testWidgets(
    'manual confirmation requires verified proof and acknowledgment, sends exact server amount',
    (tester) async {
      final bodies = <Map<String, dynamic>>[];
      var changed = 0;
      final api = client((request) async {
        if (request.url.path.endsWith('upload-url')) {
          return ok({
            'fileId': 'f1',
            'method': 'PUT',
            'headers': {'Content-Type': file.mimeType},
            'uploadUrl': 'https://storage.test/p',
            'expiresIn': 300,
          });
        }
        if (request.url.path.endsWith('complete')) {
          return ok({
            'id': 'f1',
            'kind': 'PAYOUT_PROOF',
            'verifiedAt': DateTime.now().toUtc().toIso8601String(),
          });
        }
        bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        return ok(row(status: 'PAID', version: 3));
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: PayoutActionPanel(
                api: api,
                payout: DriverPayout.fromJson(
                  row(status: 'PROCESSING', version: 2),
                ),
                onChanged: () async {
                  changed++;
                },
                pick: () async => file,
                put: (_, _) async {},
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Action'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enregistrer le paiement effectué').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Motif (3 à 500 caractères)'),
        'Paiement vérifié',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Référence du paiement externe'),
        ' bank 123 ',
      );
      await tester.ensureVisible(find.text('Confirmer la validation'));
      await tester.tap(find.text('Confirmer la validation'));
      await tester.pumpAndSettle();
      expect(bodies, isEmpty);
      await tester.ensureVisible(
        find.text('Déposer le justificatif (PDF, PNG, JPEG · 5 Mio max.)'),
      );
      await tester.tap(
        find.text('Déposer le justificatif (PDF, PNG, JPEG · 5 Mio max.)'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Justificatif vérifié : preuve.pdf'), findsOneWidget);
      await tester.ensureVisible(find.byType(CheckboxListTile));
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Confirmer la validation'));
      await tester.tap(find.text('Confirmer la validation'));
      await tester.pumpAndSettle();
      expect(bodies.single['amount'], 1200);
      expect(bodies.single['paymentReference'], 'BANK123');
      expect(bodies.single['expectedVersion'], 2);
      expect(bodies.single['proofFileId'], 'f1');
      expect(changed, 1);
    },
  );
  testWidgets('signed proof opens only on explicit second click and expires', (
    tester,
  ) async {
    final opened = <Uri>[];
    final api = client(
      (_) async => ok({
        'url': 'https://storage.test/p?signature=synthetic',
        'expiresIn': 2,
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PayoutProofViewer(
            api: api,
            payoutId: 'p1',
            fileId: 'f1',
            open: opened.add,
          ),
        ),
      ),
    );
    await tester.tap(find.text('Préparer un accès privé'));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    await tester.tap(find.text('Ouvrir le justificatif'));
    expect(opened.length, 1);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 3)),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Ouvrir le justificatif'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

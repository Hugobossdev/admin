import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/core/private_document_link.dart';
import 'package:miadounou_admin/features/shell/driver_documents.dart';

AdminApiClient client(Future<http.Response> Function(http.Request) handler) =>
    AdminApiClient(
        baseUrl: 'https://core.test/api/v1',
        client: MockClient(handler),
      )
      ..accessToken = 'test'
      ..permissions = {'drivers.write'};
http.Response link({
  String url = 'https://storage.test/private?signature=test',
  int seconds = 120,
}) => http.Response(
  jsonEncode({
    'data': {'url': url, 'expiresIn': seconds},
  }),
  200,
);

void main() {
  test('expired private access cannot be reused', () {
    expect(
      PrivateDocumentLink(
        Uri.parse('https://storage.test/file'),
        DateTime.now().subtract(const Duration(seconds: 1)),
      ).expired,
      true,
    );
  });
  test('private access binds driver and file and authenticates', () async {
    final api = client((request) async {
      expect(
        request.url.path,
        '/api/v1/admin/drivers/driver-1/documents/file-1/download-url',
      );
      expect(request.headers['authorization'], 'Bearer test');
      return link();
    });
    final result = await api.driverDocument('driver-1', 'file-1');
    expect(result.expired, false);
    expect(
      result.expiresAt.difference(DateTime.now()).inSeconds,
      lessThanOrEqualTo(120),
    );
  });
  test('read-only reviewer never requests a signed URL', () async {
    final api = client((_) async => throw StateError('must not request'))
      ..permissions = {'drivers.read'};
    await expectLater(
      api.driverDocument('d', 'f'),
      throwsA(
        isA<AdminApiException>().having((e) => e.statusCode, 'status', 403),
      ),
    );
  });
  for (final url in [
    'javascript:alert(1)',
    'https://user:password@storage.test/file',
    'http://storage.test/file',
  ]) {
    test('rejects unsafe URL $url', () async {
      final api = client((_) async => link(url: url));
      await expectLater(
        api.driverDocument('d', 'f'),
        throwsA(isA<AdminApiException>()),
      );
    });
  }
  testWidgets(
    'opens only after explicit click; expiry and logout clear access',
    (tester) async {
      var calls = 0;
      final opened = <Uri>[];
      final api = client((_) async {
        calls++;
        return link(seconds: 2);
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DriverDocuments(
              api: api,
              driverId: 'd',
              documents: const [
                {'kind': 'IDENTITY', 'fileId': 'f'},
              ],
              open: opened.add,
            ),
          ),
        ),
      );
      await tester.tap(find.text('Préparer un accès privé'));
      await tester.pumpAndSettle();
      expect(opened, isEmpty);
      await tester.tap(find.text('Ouvrir le justificatif'));
      expect(opened, hasLength(1));
      api.sessionVersion.value++;
      await tester.pump();
      expect(find.text('Ouvrir le justificatif'), findsNothing);
      await tester.tap(find.text('Préparer un accès privé'));
      await tester.pumpAndSettle();
      expect(calls, 2);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('missing document error can be retried without exposing URL', (
    tester,
  ) async {
    var calls = 0;
    final api = client(
      (_) async => ++calls == 1
          ? http.Response(jsonEncode({'message': 'Document indisponible'}), 404)
          : link(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DriverDocuments(
            api: api,
            driverId: 'd',
            documents: const [
              {'kind': 'IDENTITY', 'fileId': 'f'},
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.text('Préparer un accès privé'));
    await tester.pumpAndSettle();
    expect(find.text('Ouvrir le justificatif'), findsNothing);
    await tester.tap(find.text('Préparer un accès privé'));
    await tester.pumpAndSettle();
    expect(find.text('Ouvrir le justificatif'), findsOneWidget);
    expect(find.textContaining('signature=test'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}

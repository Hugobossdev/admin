import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/shell/operations_page.dart';

http.Response ok(dynamic data) => http.Response(
  jsonEncode({'data': data}),
  200,
  headers: {'content-type': 'application/json'},
);

Future<List<Uri>> pump(WidgetTester tester, int toReview) async {
  final lists = <Uri>[];
  final api =
      AdminApiClient(
          baseUrl: 'http://localhost/api/v1',
          client: MockClient((r) async {
            if (r.url.path.endsWith('/drivers/to-review')) {
              return ok({'toReview': toReview});
            }
            lists.add(r.url);
            return ok([
              {
                'userId': 'd1',
                'fullName': 'Afi Mensah',
                'city': 'Lomé',
                'status': 'APPROVED',
                'availability': 'AVAILABLE',
                'lastSeenAt': null,
              },
              {
                'userId': 'd2',
                'fullName': 'Yao',
                'city': 'Kara',
                'status': 'SUBMITTED',
                'availability': 'OFFLINE',
                'lastSeenAt': '2026-11-20T10:30:00.000Z',
              },
            ]);
          }),
        )
        ..accessToken = 'token'
        ..permissions = {'drivers.read'};
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: OperationsPage(api: api, page: 8, role: 'ADMIN'),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return lists;
}

void main() {
  testWidgets('défaut « À examiner » avec compteur et dernière activité', (
    tester,
  ) async {
    final lists = await pump(tester, 3);
    expect(lists.single.queryParameters['status'], 'SUBMITTED');
    expect(find.text('3 dossiers à examiner'), findsOneWidget);
    expect(find.text('Dernière activité'), findsNWidgets(2));
    expect(find.text('jamais'), findsOneWidget);
    expect(find.textContaining('20/11'), findsOneWidget);
  });

  testWidgets('sans dossier à examiner : Tous, puis filtres envoyés', (
    tester,
  ) async {
    final lists = await pump(tester, 0);
    expect(lists.single.queryParameters.containsKey('status'), isFalse);
    expect(find.text('0 dossiers à examiner'), findsOneWidget);

    await tester.tap(find.text('Refusés'));
    await tester.pumpAndSettle();
    expect(lists.last.queryParameters['status'], 'REJECTED');

    await tester.tap(find.byKey(const ValueKey('driver-availability')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('En course').last);
    await tester.pumpAndSettle();
    expect(lists.last.queryParameters['availability'], 'BUSY');

    await tester.enterText(find.byKey(const ValueKey('driver-search')), 'af');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(lists.last.queryParameters['q'], 'af');
    expect(lists.last.queryParameters['status'], 'REJECTED');
  });
}

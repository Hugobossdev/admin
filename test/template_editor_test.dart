import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/express/express_supervision_page.dart';

http.Response ok(dynamic data) => http.Response(
  jsonEncode({'data': data}),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, dynamic> ready({bool modified = false}) => {
  'event': 'ORDER_READY',
  'title': modified ? 'C’est prêt' : 'Commande prête',
  'body': modified ? 'Ta commande t’attend.' : 'Votre commande est prête.',
  'audience': 'customer',
  'email': false,
  'editable': true,
  'modified': modified,
  'defaultTitle': 'Commande prête',
  'defaultBody': 'Votre commande est prête.',
};
const refunded = {
  'event': 'PAYMENT_REFUNDED',
  'title': 'Remboursement effectué',
  'body': 'Votre remboursement a été effectué.',
  'audience': 'customer',
  'email': true,
  'editable': false,
  'modified': false,
};
// Serveur plus ancien : aucun champ « editable ».
const legacy = {
  'event': 'ORDER_CREATED',
  'title': 'Commande enregistrée',
  'body': 'Votre commande EXPRESS a été enregistrée.',
  'audience': 'customer',
  'email': false,
};

Future<List<http.Request>> open(
  WidgetTester tester,
  List<Map<String, dynamic>> Function() templates, {
  Set<String> permissions = const {
    'orders.read',
    'system.read',
    'system.write',
  },
  http.Response Function(http.Request)? onPost,
}) async {
  final posts = <http.Request>[];
  final api =
      AdminApiClient(
          baseUrl: 'http://localhost/api/v1',
          client: MockClient((request) async {
            final path = request.url.path;
            if (request.method == 'POST') {
              posts.add(request);
              return onPost?.call(request) ?? ok(ready());
            }
            if (path.endsWith('/notification-templates')) {
              return ok({'items': templates()});
            }
            if (path.endsWith('/notifications')) {
              return ok({
                'items': [],
                'failures': {'push': 0, 'email': 0},
              });
            }
            if (path.endsWith('/overview')) {
              return ok({
                'period': {'label': 'Aujourd’hui'},
                'today': 0,
                'total': 0,
                'inDelivery': 0,
                'incidents': 0,
                'counts': <String, dynamic>{},
              });
            }
            return http.Response('{}', 404);
          }),
        )
        ..accessToken = 'synthetic'
        ..permissions = permissions;
  tester.view.physicalSize = const Size(1400, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: ExpressSupervisionPage(api: api)),
    ),
  );
  await tester.pumpAndSettle();
  return posts;
}

void main() {
  testWidgets('only fixed texts can be edited', (tester) async {
    await open(tester, () => [ready(), refunded, legacy]);
    expect(find.text('Modifier'), findsOneWidget);
    expect(find.text('Texte calculé, non modifiable'), findsOneWidget);
    expect(find.text('Commande enregistrée · client'), findsOneWidget);
    expect(find.text('Modifié'), findsNothing);
  });

  testWidgets('an administrator saves a new title and text', (tester) async {
    var saved = false;
    final posts = await open(
      tester,
      () => [ready(modified: saved)],
      onPost: (_) {
        saved = true;
        return ok(ready(modified: true));
      },
    );
    await tester.tap(find.text('Modifier'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Commande prête'), findsOneWidget);
    expect(find.text('Rétablir le texte d’origine'), findsNothing);
    await tester.enterText(find.byType(TextField).first, ' C’est prêt ');
    await tester.enterText(
      find.byType(TextField).last,
      'Ta commande t’attend.',
    );
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(
      posts.single.url.path,
      '/api/v1/admin/express/notification-templates/ORDER_READY',
    );
    expect(jsonDecode(utf8.decode(posts.single.bodyBytes)), {
      'title': 'C’est prêt',
      'body': 'Ta commande t’attend.',
    });
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('C’est prêt · client'), findsOneWidget);
    expect(find.text('Modifié'), findsOneWidget);
  });

  testWidgets('an edited text can be restored to the original', (tester) async {
    var restored = false;
    final posts = await open(
      tester,
      () => [ready(modified: !restored)],
      onPost: (_) {
        restored = true;
        return ok(ready());
      },
    );
    expect(find.text('Modifié'), findsOneWidget);
    await tester.tap(find.text('Modifier'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Texte d’origine : Commande prête'),
      findsOneWidget,
    );
    await tester.tap(find.text('Rétablir le texte d’origine'));
    await tester.pumpAndSettle();
    expect(
      posts.single.url.path,
      '/api/v1/admin/express/notification-templates/ORDER_READY/reset',
    );
    expect(find.text('Commande prête · client'), findsOneWidget);
    expect(find.text('Modifié'), findsNothing);
  });

  testWidgets('an empty text cannot be saved and a refusal is shown', (
    tester,
  ) async {
    final posts = await open(
      tester,
      () => [ready()],
      onPost: (_) => http.Response(
        jsonEncode({
          'error': {'code': 'BAD_REQUEST', 'message': 'Texte refusé.'},
        }),
        400,
        headers: {'content-type': 'application/json; charset=utf-8'},
      ),
    );
    await tester.tap(find.text('Modifier'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '   ');
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Enregistrer'),
          )
          .onPressed,
      isNull,
    );
    await tester.enterText(find.byType(TextField).first, 'Prêt');
    await tester.pump();
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(posts, hasLength(1));
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Texte refusé.'), findsOneWidget);
  });

  testWidgets('without the right to change the system there is no button', (
    tester,
  ) async {
    await open(
      tester,
      () => [ready()],
      permissions: {'orders.read', 'system.read'},
    );
    expect(find.text('Commande prête · client'), findsOneWidget);
    expect(find.text('Modifier'), findsNothing);
  });
}

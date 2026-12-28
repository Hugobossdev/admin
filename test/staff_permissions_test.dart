import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/identity/staff_permissions_dialog.dart';
import 'package:miadounou_admin/features/shell/operation_actions.dart';
import 'package:miadounou_admin/features/shell/operations_page.dart';

const member = '11111111-1111-4111-8111-111111111111';

http.Response reply(dynamic data, {int status = 200}) => http.Response(
  jsonEncode(
    status < 400
        ? {'data': data}
        : {
            'error': {'code': 'TEST', 'message': 'Refus du serveur'},
          },
  ),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, dynamic> item(
  String permission, {
  bool fromProfile = false,
  String? change,
  String? locked,
}) => {
  'permission': permission,
  'fromProfile': fromProfile,
  'effective': change == null ? fromProfile : change == 'granted',
  'change': change,
  'locked': locked,
};

Map<String, dynamic> sheet({
  List<Map<String, dynamic>>? items,
  bool adjustable = true,
}) => {
  'id': member,
  'displayName': 'Kodjo',
  'role': 'STAFF',
  'adminProfile': 'preparateur',
  'adjustable': adjustable,
  'items':
      items ??
      [
        item('kitchens.read', fromProfile: true, locked: 'always'),
        item('orders.read', fromProfile: true),
        item('orders.cancel'),
        item('production.write', fromProfile: true),
        item('finance.refund', locked: 'staff'),
        item('iam.manage', locked: 'access'),
        item('future.right'),
      ],
};

/// Ouvre la fenêtre depuis un bouton, pour observer sa fermeture et son résultat.
Future<List<bool?>> open(
  WidgetTester tester,
  Future<http.Response> Function(http.Request) send,
) async {
  tester.view.physicalSize = const Size(1200, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = AdminApiClient(
    baseUrl: 'https://api.example.test/api/v1',
    client: MockClient(send),
  )..accessToken = 'token';
  final results = <bool?>[];
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => results.add(
              await showDialog<bool>(
                context: context,
                builder: (_) => StaffPermissionsDialog(
                  api: api,
                  memberId: member,
                  name: 'Kodjo',
                ),
              ),
            ),
            child: const Text('ouvrir'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('ouvrir'));
  await tester.pumpAndSettle();
  return results;
}

CheckboxListTile box(WidgetTester tester, String label) =>
    tester.widget(find.widgetWithText(CheckboxListTile, label));

void main() {
  testWidgets('les droits sont groupés par domaine, en clair', (tester) async {
    final calls = <String>[];
    await open(tester, (request) async {
      calls.add('${request.method} ${request.url.path}');
      return reply(sheet());
    });
    expect(calls, ['GET /api/v1/admin/staff/$member/permissions']);
    expect(find.text('Droits de Kodjo'), findsOneWidget);
    expect(find.textContaining('Préparateur'), findsOneWidget);
    for (final label in ['Commandes', 'Production', 'Finance', 'Accès']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(box(tester, 'Voir les commandes').value, true);
    expect(box(tester, 'Annuler une commande').value, false);
    // Un droit que cette version de l'admin ne connaît pas reste visible, par son code.
    expect(box(tester, 'future.right').value, false);
    // Verrouillés : grisés, avec la raison.
    for (final (label, reason) in [
      ('Rembourser', 'Indisponible pour le personnel de cuisine'),
      ('Gérer les accès de l’équipe', 'Réservé au super administrateur'),
      ('Voir les cuisines', 'Accordé à toute l’équipe'),
    ]) {
      expect(box(tester, label).onChanged, isNull, reason: label);
      expect(find.text(reason), findsOneWidget, reason: label);
    }
    expect(find.text('Ajouté'), findsNothing);
    expect(find.text('Retiré'), findsNothing);
  });

  testWidgets('cocher et décocher envoie les écarts avec le motif', (
    tester,
  ) async {
    final posts = <Map<String, dynamic>>[];
    final results = await open(tester, (request) async {
      if (request.method == 'POST') {
        expect(request.url.path, '/api/v1/admin/staff/$member/permissions');
        posts.add(jsonDecode(request.body) as Map<String, dynamic>);
      }
      return reply(sheet());
    });
    FilledButton save() =>
        tester.widget(find.widgetWithText(FilledButton, 'Enregistrer'));
    expect(save().onPressed, isNull, reason: 'rien à enregistrer');

    await tester.tap(find.text('Annuler une commande'));
    await tester.tap(find.text('Agir sur la production'));
    await tester.pump();
    expect(find.text('Ajouté'), findsOneWidget);
    expect(find.text('Retiré'), findsOneWidget);
    expect(save().onPressed, isNull, reason: 'motif manquant');

    await tester.enterText(find.byType(TextField), '  Renfort du soir ');
    await tester.pump();
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(posts, [
      {
        'granted': ['orders.cancel'],
        'revoked': ['production.write'],
        'reason': 'Renfort du soir',
      },
    ]);
    expect(results, [true]);
    expect(find.text('Droits de Kodjo'), findsNothing);
  });

  testWidgets('« Revenir au profil » efface les ajustements du membre', (
    tester,
  ) async {
    final posts = <Map<String, dynamic>>[];
    await open(tester, (request) async {
      if (request.method == 'POST') {
        posts.add(jsonDecode(request.body) as Map<String, dynamic>);
      }
      return reply(
        sheet(
          items: [
            item('orders.read', fromProfile: true),
            item('orders.cancel', change: 'granted'),
            item('production.write', fromProfile: true, change: 'revoked'),
          ],
        ),
      );
    });
    expect(box(tester, 'Annuler une commande').value, true);
    expect(box(tester, 'Agir sur la production').value, false);
    expect(find.text('Ajouté'), findsOneWidget);
    expect(find.text('Retiré'), findsOneWidget);

    await tester.tap(find.text('Revenir au profil'));
    await tester.pump();
    expect(box(tester, 'Annuler une commande').value, false);
    expect(box(tester, 'Agir sur la production').value, true);
    expect(find.text('Ajouté'), findsNothing);
    expect(find.text('Retiré'), findsNothing);

    await tester.enterText(find.byType(TextField), 'Fin du renfort');
    await tester.pump();
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(posts, [
      {
        'granted': <String>[],
        'revoked': <String>[],
        'reason': 'Fin du renfort',
      },
    ]);
  });

  testWidgets('un profil non ajustable se consulte sans se modifier', (
    tester,
  ) async {
    await open(tester, (_) async => reply(sheet(adjustable: false)));
    expect(
      find.text('Les droits de ce profil ne sont pas ajustables.'),
      findsOneWidget,
    );
    expect(box(tester, 'Annuler une commande').onChanged, isNull);
    expect(find.text('Enregistrer'), findsNothing);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('le refus du serveur s’affiche et la fenêtre reste ouverte', (
    tester,
  ) async {
    final results = await open(
      tester,
      (request) async =>
          request.method == 'POST' ? reply(null, status: 400) : reply(sheet()),
    );
    await tester.tap(find.text('Annuler une commande'));
    await tester.enterText(find.byType(TextField), 'Renfort du soir');
    await tester.pump();
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(find.text('Refus du serveur'), findsOneWidget);
    expect(find.text('Droits de Kodjo'), findsOneWidget);
    expect(results, isEmpty);
    // Le choix de l'utilisateur n'est pas perdu.
    expect(box(tester, 'Annuler une commande').value, true);
  });

  testWidgets('un serveur plus ancien l’explique au lieu d’une erreur brute', (
    tester,
  ) async {
    await open(tester, (_) async => reply(null, status: 404));
    expect(
      find.text('Le serveur ne propose pas encore les droits par membre.'),
      findsOneWidget,
    );
    expect(find.text('Enregistrer'), findsNothing);
  });

  testWidgets('un droit coché sans celui dont il dépend est signalé', (
    tester,
  ) async {
    await open(
      tester,
      (_) async => reply(
        sheet(
          items: [
            item('orders.cancel'),
            item('orders.cancel_dispatched'),
            item('customers.read', fromProfile: true),
            item('customers.pii', fromProfile: true),
          ],
        ),
      ),
    );
    const cancelNote = 'Ajouté · sans effet sans « Annuler une commande »';
    expect(find.textContaining('sans effet'), findsNothing);
    await tester.tap(find.text('Annuler après affectation d’un livreur'));
    await tester.pump();
    expect(find.text(cancelNote), findsOneWidget);
    await tester.tap(find.text('Annuler une commande'));
    await tester.pump();
    expect(find.text(cancelNote), findsNothing);
    // Retirer le droit de base rend inutile celui qui en dépend.
    await tester.tap(find.text('Voir les clients'));
    await tester.pump();
    expect(find.text('Sans effet sans « Voir les clients »'), findsOneWidget);
  });

  testWidgets('la fenêtre prévient des deux effets à connaître', (
    tester,
  ) async {
    await open(tester, (_) async => reply(sheet()));
    expect(find.textContaining('à sa prochaine connexion'), findsOneWidget);
    expect(find.textContaining('invitation en attente'), findsOneWidget);
  });

  testWidgets('un membre introuvable n’est pas pris pour un serveur ancien', (
    tester,
  ) async {
    await open(
      tester,
      (_) async => http.Response(
        jsonEncode({
          'error': {'code': 'NOT_FOUND', 'message': 'Membre introuvable.'},
        }),
        404,
        headers: {'content-type': 'application/json; charset=utf-8'},
      ),
    );
    expect(find.text('Membre introuvable.'), findsOneWidget);
  });

  test('la ligne d’un membre propose « Droits »', () {
    final actions = operationsFor('/admin/staff', {'id': member}, 'ADMIN');
    final action = actions.singleWhere((a) => a.title == 'Droits');
    expect(action.path, '/admin/staff/$member/permissions');
    expect(action.permission, 'iam.manage');
    // Pas de droits à régler avant que le membre existe.
    expect(
      operationsFor(
        '/admin/staff',
        null,
        'ADMIN',
      ).any((a) => a.title == 'Droits'),
      false,
    );
  });

  testWidgets('le bouton « Droits » de la liste ouvre la fenêtre du membre', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api =
        AdminApiClient(
            baseUrl: 'https://api.example.test/api/v1',
            client: MockClient(
              (request) async => request.url.path.endsWith('/permissions')
                  ? reply(sheet())
                  : reply({
                      'hasMore': false,
                      'items': [
                        {
                          'id': member,
                          'displayName': 'Kodjo',
                          'email': 'kodjo@example.test',
                          'role': 'STAFF',
                          'adminProfile': 'preparateur',
                          'active': true,
                        },
                      ],
                    }),
            ),
          )
          ..accessToken = 'token'
          ..permissions = {'iam.manage'};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OperationsPage(api: api, page: 12, role: 'ADMIN'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Droits'));
    await tester.pumpAndSettle();
    expect(find.text('Droits de Kodjo'), findsOneWidget);
    expect(find.text('Annuler une commande'), findsOneWidget);
  });
}

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/shell/purchase_order_form.dart';

import 'support/mutation_backend.dart';

http.Response ok(dynamic data) => http.Response(
  jsonEncode({'data': data}),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

class PurchaseFixture {
  bool reload = false, loadFails = false, rejectCreate = false;
  int creates = 0;
  late final MutationBackend backend = MutationBackend(native);
  late final api =
      AdminApiClient(
          baseUrl: 'https://core.test/api/v1',
          client: MockClient(backend.call),
        )
        ..accessToken = 'test'
        ..permissions = {'purchases.read', 'purchases.write', 'inventory.read'}
        ..kitchenScope.configure(const [
          AdminDashboardKitchen(id: 'kitchen', name: 'Cuisine test'),
        ], role: 'ADMIN');
  Future<http.Response> native(http.Request request) async {
    if (request.url.path.endsWith('/suppliers')) {
      if (loadFails) return http.Response('{}', 503);
      return ok({
        'items': [
          {
            'id': reload ? 'supplier-b' : 'supplier-a',
            'name': reload ? 'Fournisseur B' : 'Fournisseur A',
            'active': true,
          },
        ],
        'hasMore': false,
      });
    }
    if (request.url.path.endsWith('/ingredients')) {
      return ok({
        'items': [
          {'id': 'rice', 'name': 'Riz', 'unit': 'kg', 'kitchenId': 'kitchen'},
        ],
        'total': 1,
      });
    }
    expect(request.url.path, '/api/v1/admin/purchase-orders');
    creates++;
    return rejectCreate
        ? http.Response(
            jsonEncode({'message': 'Fournisseur devenu inactif'}),
            400,
          )
        : ok({'id': 'purchase', 'status': 'ORDERED', 'total': 100});
  }
}

Future<void> open(WidgetTester tester, PurchaseFixture f) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showDialog<bool>(
              context: context,
              builder: (_) => PurchaseOrderDialog(api: f.api),
            ),
            child: const Text('Achats'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Achats'));
  await tester.pumpAndSettle();
}

Future<void> select(WidgetTester tester, int index, String label) async {
  final field = find.byType(DropdownButtonFormField<String>).at(index);
  await tester.ensureVisible(field);
  await tester.tap(field);
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

Future<void> submit(WidgetTester tester) async {
  await tester.ensureVisible(find.text('Créer le bon'));
  await tester.tap(find.text('Créer le bon'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'reload removes an inactive selected supplier and allows a corrected new intent',
    (tester) async {
      final f = PurchaseFixture()..rejectCreate = true;
      await open(tester, f);
      await select(tester, 0, 'Fournisseur A');
      await select(tester, 1, 'Riz (kg)');
      await submit(tester);
      expect(f.creates, 1);
      f.reload = true;
      f.rejectCreate = false;
      await tester.ensureVisible(find.text('Recharger les choix'));
      await tester.tap(find.text('Recharger les choix'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Fournisseur A'), findsNothing);
      await submit(tester);
      expect(f.creates, 1);
      expect(find.text('Fournisseur requis'), findsOneWidget);
      await select(tester, 0, 'Fournisseur B');
      await submit(tester);
      expect(f.creates, 2);
      expect(
        f.backend.events.where(
          (e) => e == 'POST /api/v1/admin/mutation-intents',
        ),
        hasLength(2),
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'failed choice refresh blocks stale submissions until retry succeeds',
    (tester) async {
      final f = PurchaseFixture()..rejectCreate = true;
      await open(tester, f);
      await select(tester, 0, 'Fournisseur A');
      await select(tester, 1, 'Riz (kg)');
      await submit(tester);
      f.loadFails = true;
      await tester.ensureVisible(find.text('Recharger les choix'));
      await tester.tap(find.text('Recharger les choix'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Créer le bon'),
            )
            .onPressed,
        isNull,
      );
      expect(f.creates, 1);
      f.loadFails = false;
      f.rejectCreate = false;
      await tester.tap(find.text('Recharger les choix'));
      await tester.pumpAndSettle();
      await submit(tester);
      expect(f.creates, 2);
      await tester.pumpWidget(const SizedBox());
    },
  );
  for (final contextChange in ['session', 'kitchen']) {
    testWidgets('changed $contextChange disables purchase creation', (
      tester,
    ) async {
      final f = PurchaseFixture();
      await open(tester, f);
      if (contextChange == 'session') {
        f.api.sessionVersion.value++;
      } else {
        f.api.kitchenScope.select(null);
      }
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Créer le bon'),
            )
            .onPressed,
        isNull,
      );
      expect(f.creates, 0);
      await tester.pumpWidget(const SizedBox());
    });
  }
  for (final width in [320.0, 768.0]) {
    testWidgets(
      'validates and edits lines at width $width without duplicate or fractional writes',
      (tester) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final f = PurchaseFixture();
        await open(tester, f);
        await select(tester, 0, 'Fournisseur A');
        await select(tester, 1, 'Riz (kg)');
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Coût unitaire (XOF)'),
          '1.5',
        );
        await submit(tester);
        expect(f.creates, 0);
        await tester.ensureVisible(
          find.widgetWithText(TextFormField, 'Coût unitaire (XOF)'),
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Coût unitaire (XOF)'),
          '100',
        );
        await tester.ensureVisible(find.text('Ajouter un ingrédient'));
        await tester.tap(find.text('Ajouter un ingrédient'));
        await tester.pumpAndSettle();
        await select(tester, 2, 'Riz (kg)');
        await submit(tester);
        expect(f.creates, 0);
        expect(
          find.text('Un ingrédient ne peut figurer qu’une fois.'),
          findsOneWidget,
        );
        await tester.ensureVisible(find.text('Retirer la ligne').first);
        await tester.tap(find.text('Retirer la ligne').first);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await submit(tester);
        expect(f.creates, 1);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}

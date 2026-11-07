import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/shell/inventory_forms.dart';
import 'package:miadounou_admin/main.dart' as app;

import 'catalog_editor_test.dart' as f;
import 'support/mutation_backend.dart';

final ingredient = AdminIngredientRecord.fromJson({
  'id': f.b,
  'kitchenId': f.a,
  'name': 'Œuf',
  'unit': 'piece',
  'quantity': 15,
  'reserved': 4,
  'costMinor': 100,
  'threshold': 2,
  'allergens': ['œuf'],
  'updatedAt': '2026-11-04T08:00:00.000Z',
});
final captureKey = GlobalKey();

Future<void> capture(WidgetTester tester, String name) async {
  const directory = String.fromEnvironment('MANUAL_STOCK_CAPTURE_DIR');
  if (directory.isEmpty) return;
  await tester.runAsync(() async {
    final boundary =
        captureKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('$directory/$name.png').writeAsBytes(data!.buffer.asUint8List());
    image.dispose();
  });
}

Future<void> host(
  WidgetTester tester,
  AdminApiClient api, {
  bool edit = false,
}) async {
  await tester.pumpWidget(
    RepaintBoundary(
      key: captureKey,
      child: MaterialApp(
        theme: app.adminTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => edit
                  ? editIngredient(context, api, f.a, ingredient)
                  : changeIngredientStock(context, api, ingredient),
              child: const Text('Ouvrir'),
            ),
          ),
        ),
      ),
    ),
  );
  await f.press(tester, 'Ouvrir');
}

void main() {
  setUpAll(() async {
    for (final weight in [400, 500, 600, 700, 800]) {
      await (FontLoader('Manrope')..addFont(
            File('assets/fonts/Manrope-$weight.ttf')
                .readAsBytes()
                .then(ByteData.sublistView),
          ))
          .load();
    }
  });

  testWidgets(
    'direct ingredient cost needs inventory permission only and no supplier',
    (tester) async {
      Map<String, dynamic>? sent;
      final api = f.apiFor((request) async {
        expect(request.method, 'PUT');
        expect(request.url.path, '/api/v1/admin/ingredients/${f.b}');
        sent = jsonDecode(request.body);
        return f.ok({'id': f.b, ...sent!});
      })..permissions = {'inventory.write'};
      await host(tester, api, edit: true);
      await f.enter(tester, 'Coût en XOF / piece', '125');
      await f.enter(
        tester,
        'Motif (3 à 500 caractères)',
        'Ticket cuisine du 4 novembre',
      );
      await f.press(tester, 'Confirmer');
      expect(sent!['costMinor'], 125);
      expect(sent!.containsKey('supplierId'), false);
      expect(sent!['allergens'], ['œuf']);
      expect(sent!['expectedUpdatedAt'], ingredient.updatedAt);
    },
  );

  for (final width in [390.0, 1280.0]) {
    testWidgets(
      'manual stock at $width uses positive adjustment and recovers a lost receipt',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 900);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        var effects = 0;
        final backend = MutationBackend((request) async {
          expect(
            request.url.path,
            '/api/v1/admin/ingredients/${f.b}/adjustments',
          );
          expect(jsonDecode(request.body), {
            'quantity': 5,
            'reason': 'Ticket cuisine du 4 novembre',
          });
          effects++;
          return f.ok({'id': f.b, 'quantity': 20, 'reserved': 4});
        })..loseResponse = true;
        final api = f.apiFor(backend.call)..permissions = {'inventory.write'};
        api.kitchenScope.select(f.a);
        await host(tester, api);
        await f.press(tester, 'Entrée manuelle sans fournisseur');
        await f.enter(
          tester,
          'Motif (3 à 500 caractères)',
          'Ticket cuisine du 4 novembre',
        );
        for (final invalid in ['-2', '0']) {
          await f.enter(tester, 'Quantité ajoutée · piece', invalid);
          await f.press(tester, 'Confirmer');
          expect(effects, 0);
          expect(backend.events, isEmpty);
        }
        await f.enter(tester, 'Quantité ajoutée · piece', '5');
        await capture(tester, 'manual-entry-${width.toInt()}');
        await f.press(tester, 'Confirmer');
        expect(effects, 1);
        expect(
          backend.events.where((e) => e.endsWith('/execute')),
          hasLength(1),
        );
        expect(find.text('Entrée manuelle · Œuf'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/orders/catalog_editor.dart';
import 'package:miadounou_admin/main.dart' as app;

import 'catalog_editor_test.dart' as f;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    if (const bool.fromEnvironment('CAPTURE_CORRECTIONS')) {
      for (final entry in {
        'Manrope': '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
        'MaterialIcons': '/home/hugo/development/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
      }.entries) {
        final loader = FontLoader(entry.key)
          ..addFont(
            File(entry.value)
                .readAsBytes()
                .then((b) => ByteData.sublistView(b)),
          );
        await loader.load();
      }
    }
  });
  test('historical recipes stay active; draft status is read explicitly', () {
    expect(f.recipe.status, 'ACTIVE');
    expect(AdminRecipeRecord.fromJson({'status': 'DRAFT'}).status, 'DRAFT');
  });
  for (final width in [390.0, 1100.0]) {
    testWidgets('recipe draft remains a draft when edited at width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Map<String, dynamic>? sent;
      final api = f.apiFor((request) async {
        sent = jsonDecode(request.body);
        return f.ok({...sent!, 'id': f.r, 'version': 2});
      });
      final draft = AdminRecipeRecord.fromJson({
        'id': f.r,
        'kitchenId': f.a,
        'productId': f.p,
        'name': '[TEST] Bol à composer',
        'status': 'DRAFT',
        'version': 1,
        'instructions':
            'DONNÉES DE TEST — grammages proposés à valider en cuisine.',
        'ingredients': [
          {'ingredientId': f.b, 'quantity': 100},
        ],
      });
      final captureKey = GlobalKey();
      await f.host(
        tester,
        () => RepaintBoundary(
          key: captureKey,
          child: CatalogEditorDialog(
            api: api,
            kind: CatalogEditorKind.recipe,
            kitchenId: f.a,
            recipe: draft,
            products: [f.product],
            ingredients: [f.ingredient],
          ),
        ),
        theme: app.adminTheme(),
      );
      expect(find.text('Brouillon'), findsOneWidget);
      expect(find.textContaining('aucune réservation'), findsOneWidget);
      expect(tester.takeException(), isNull);
      if (const bool.fromEnvironment('CAPTURE_CORRECTIONS')) {
        await tester.runAsync(() async {
          final boundary =
              captureKey.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final img = await boundary.toImage(pixelRatio: 1);
          final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
          final file = File(
            'docs/testing/evidence/catalogue-test-data-20261103/recipe-draft-${width.toInt()}.png',
          );
          await file.parent.create(recursive: true);
          await file.writeAsBytes(bytes!.buffer.asUint8List());
          img.dispose();
        });
      }
      await f.enter(
        tester,
        'Motif obligatoire',
        'Consignes relues, recette toujours en brouillon',
      );
      await f.press(tester, 'Enregistrer');
      expect(sent!['status'], 'DRAFT');
      expect(sent!['expectedVersion'], 1);
    });
  }
  testWidgets('activation requires an explicit status change in the editor', (
    tester,
  ) async {
    Map<String, dynamic>? sent;
    final api = f.apiFor((request) async {
      sent = jsonDecode(request.body);
      return f.ok({...sent!, 'id': f.r, 'version': 2});
    });
    final draft = AdminRecipeRecord.fromJson({
      'id': f.r,
      'kitchenId': f.a,
      'productId': f.p,
      'name': 'Recette test',
      'status': 'DRAFT',
      'version': 1,
      'instructions': 'Recette à vérifier',
      'ingredients': [
        {'ingredientId': f.b, 'quantity': 100},
      ],
    });
    await f.host(
      tester,
      () => CatalogEditorDialog(
        api: api,
        kind: CatalogEditorKind.recipe,
        kitchenId: f.a,
        recipe: draft,
        products: [f.product],
        ingredients: [f.ingredient],
      ),
    );
    await tester.tap(
      find.widgetWithText(
        DropdownButtonFormField<String>,
        'État de la recette',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Active en production').last);
    await tester.pumpAndSettle();
    await f.enter(
      tester,
      'Motif obligatoire',
      'Activation explicite du scénario de test',
    );
    await f.press(tester, 'Enregistrer');
    expect(sent!['status'], 'ACTIVE');
  });
}

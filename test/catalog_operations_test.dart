import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/order_snapshot.dart';
import 'package:miadounou_admin/features/orders/catalog_advanced.dart';
import 'package:miadounou_admin/features/orders/catalog_editor.dart';
import 'package:miadounou_admin/features/orders/preparation_details.dart';
import 'package:miadounou_admin/main.dart' as app;

import 'catalog_editor_test.dart' as f;
import 'support/flutter_fonts.dart';

Future<void> capture(GlobalKey key, String name) async {
  if (!const bool.fromEnvironment('CAPTURE_CATALOG_OPERATIONS')) return;
  final img =
      await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary)
          .toImage(pixelRatio: 1);
  final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
  await File('../docs/testing/evidence/catalog-operations-20261103/$name.png')
      .writeAsBytes(bytes!.buffer.asUint8List());
  img.dispose();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final weight in [400, 500, 600, 700, 800]) {
      final font = FontLoader('Manrope')
        ..addFont(
          File('assets/fonts/Manrope-$weight.ttf')
              .readAsBytes()
              .then(ByteData.sublistView),
        );
      await font.load();
    }
    final icons = FontLoader('MaterialIcons')
      ..addFont(
        File(materialIconsPath()).readAsBytes().then(ByteData.sublistView),
      );
    await icons.load();
  });
  testWidgets('new Admin product stays unpublished and unavailable', (t) async {
    Map? body;
    final api = f.apiFor((r) async {
      body = jsonDecode(r.body);
      return f.ok({'id': f.p, ...body!});
    });
    await f.host(
      t,
      () => CatalogEditorDialog(
        api: api,
        kind: CatalogEditorKind.product,
        kitchenId: f.a,
      ),
      theme: app.adminTheme(),
    );
    await f.enter(t, 'Nom de l’article', 'Produit isolé');
    await f.enter(t, 'Prix XOF', '2500');
    await f.enter(t, 'Préparation (minutes)', '25');
    await f.enter(t, 'Motif obligatoire', 'Création en préparation');
    await f.press(t, 'Enregistrer');
    expect(body?['status'], 'DRAFT');
    expect(body?['available'], false);
    expect(body!.containsKey('stockQuantity'), false);
  });
  for (final width in [390.0, 1280.0]) {
    testWidgets(
      'review fields preserve statuses, portion and version at $width',
      (t) async {
        t.view.physicalSize = Size(width, 1100);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        Map? sent;
        final api = f.apiFor((r) async {
          sent = jsonDecode(r.body);
          return f.ok({'id': f.p, 'version': 8});
        });
        final key = GlobalKey();
        await f.host(
          t,
          () => RepaintBoundary(
            key: key,
            child: CatalogAdvancedDialog(
              api: api,
              product: {
                'id': f.p,
                'version': 7,
                'name': 'Produit de test isolé',
                'status': 'DRAFT',
                'tags': [],
                'modifierGroups': [],
                'metadata': {
                  'priceStatus': 'CONFIRMED',
                  'allergensStatus': 'UNVERIFIED',
                  'portion': 'Une portion cuisine',
                },
              },
            ),
          ),
          theme: app.adminTheme(),
        );
        expect(find.text('Prix confirmé'), findsOneWidget);
        expect(find.textContaining('Publier ne rend'), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.runAsync(() => capture(key, 'admin-review-${width.toInt()}'));
        await f.enter(
          t,
          'Portion réellement servie',
          'Portion précisée par la cuisine',
        );
        await f.enter(t, 'Motif de la modification', 'Fiche contrôlée');
        await f.press(t, 'Enregistrer');
        expect(sent?['expectedVersion'], 7);
        expect(sent?['priceStatus'], 'CONFIRMED');
        expect(sent?['allergensStatus'], 'UNVERIFIED');
        expect(sent?['portion'], 'Portion précisée par la cuisine');
        expect(t.takeException(), isNull);
      },
    );
    testWidgets(
      'KDS and order detail show accepted cake instructions and verification at $width',
      (t) async {
        t.view.physicalSize = Size(width, 1000);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final items = orderedSnapshot([
          {
            'id': 'i',
            'productName': 'Gâteau de test isolé',
            'quantity': 1,
            'modifiers': [
              {
                'groupId': 'size',
                'groupTitle': 'Format',
                'optionId': 's',
                'optionLabel': 'Format choisi',
              },
            ],
            'allergens': ['Lait'],
            'provenance': {'allergensStatus': 'UNVERIFIED'},
            'cake': {
              'message': 'Bonne fête',
              'referenceImageUrl': 'https://example.test/reference.png',
            },
            'manualDescription': 'Décor accepté par le client',
            'note': 'À garder au frais',
          },
        ]);
        final key = GlobalKey();
        await t.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              theme: app.adminTheme(),
              home: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: PreparationDetails(
                    items: items,
                    instructions: 'Remise en main propre',
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        for (final text in [
          'Message sur le gâteau : Bonne fête',
          'Proposition acceptée : Décor accepté par le client',
          'Format : Format choisi',
          'Allergènes : Lait',
        ]) {
          expect(find.text(text), findsOneWidget);
        }
        expect(
          find.textContaining('à confirmer avec la cuisine'),
          findsNothing,
        );
        expect(find.textContaining('trace'), findsNothing);
        expect(t.takeException(), isNull);
        await t.runAsync(
          () => capture(key, 'cake-preparation-${width.toInt()}'),
        );
      },
    );
  }
}

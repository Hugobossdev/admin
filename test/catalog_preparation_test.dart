import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/main.dart' as app;
import 'package:miadounou_admin/features/orders/catalog_preparation.dart';

import 'support/flutter_fonts.dart';

final row = <String, dynamic>{
  'id': 'dish',
  'kitchenId': 'k',
  'name': 'Attiéké au poulet braisé',
  'version': 1,
  'current': {
    'basePriceMinor': 3500,
    'stockQuantity': 0,
    'reservedQuantity': 0,
    'priceStatus': 'PROPOSED',
  },
  'proposal': {
    'description': 'Poulet braisé, attiéké et crudités.',
    'portion': '1 personne, à confirmer',
    'caveat': 'Quantités proposées à valider en cuisine.',
    'ingredients': [
      {
        'name': 'Poulet',
        'quantity': 180,
        'unit': 'g',
        'basis': 'Poids brut proposé',
      },
    ],
    'allergensToConfirm': [],
    'options': [],
    'photoBrief': 'Photographier une portion réellement servie.',
  },
  'blockers': [
    {'code': 'STOCK', 'label': 'Aucune portion disponible'},
    {'code': 'KITCHEN', 'label': 'Cuisine inactive'},
  ],
  'kitchen': {
    'name': 'Miadounou Express',
    'active': false,
    'address': '',
    'capacity': 1,
  },
  'zones': [],
  'notice': 'Bilan de préparation ; disponibilité à revalider.',
};
AdminApiClient api({bool writable = false}) {
  final a =
      AdminApiClient(
          baseUrl: 'http://localhost/api/v1',
          client: MockClient((r) async {
            expect(r.method, 'GET');
            if (r.url.path == '/api/v1/admin/catalog/products/dish') {
              return http.Response(
                jsonEncode({
                  'data': {
                    'id': 'dish',
                    'kitchenId': 'k',
                    'name': row['name'],
                    'status': 'DRAFT',
                    'stockQuantity': 0,
                    'reservedQuantity': 0,
                    'updatedAt': '2026-11-03T10:00:00.000Z',
                  },
                }),
                200,
                headers: {'content-type': 'application/json'},
              );
            }
            expect(r.url.path, '/api/v1/admin/catalog/preparation');
            return http.Response(
              jsonEncode({
                'data': {
                  'items': List.generate(
                    40,
                    (i) => {
                      ...row,
                      'id': 'dish-$i',
                      'name': i == 0 ? row['name'] : 'Plat à valider ${i + 1}',
                    },
                  ),
                  'total': 40,
                },
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }),
        )
        ..accessToken = 'test'
        ..permissions = {'catalog.read', if (writable) 'inventory.write'};
  a.kitchenScope.configure([
    const AdminDashboardKitchen(id: 'k', name: 'Miadounou Express'),
  ], role: 'ADMIN');
  return a;
}

Future<void> capture(WidgetTester tester, GlobalKey key, String name) async {
  if (!const bool.fromEnvironment('CAPTURE_PREPARATION')) return;
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('/tmp/miadounou-$name.png')
        .writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

Widget previewApp(Widget page) => Builder(
  builder: (context) {
    return MaterialApp(
      theme: app.adminTheme(),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () =>
                Navigator.of(context)
                    .push(MaterialPageRoute<void>(builder: (_) => page)),
            child: const Text('Ouvrir'),
          ),
        ),
      ),
    );
  },
);
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final weight in [400, 500, 600, 700, 800]) {
      final loader = FontLoader('Manrope')
        ..addFont(
          File('assets/fonts/Manrope-$weight.ttf')
              .readAsBytes()
              .then(ByteData.sublistView),
        );
      await loader.load();
    }
    if (const bool.fromEnvironment('CAPTURE_PREPARATION')) {
      for (final entry in {
        'Arial': '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
        'MaterialIcons': materialIconsPath(),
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
  for (final width in [360.0, 768.0, 1280.0]) {
    testWidgets('preparation table is readable at $width and makes no writes', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 800);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final client = api(), key = GlobalKey();
      await tester.pumpWidget(
        previewApp(
          RepaintBoundary(
            key: key,
            child: CatalogPreparationPage(api: client),
          ),
        ),
      );
      await tester.tap(find.text('Ouvrir'));
      await tester.pumpAndSettle();
      expect(find.text('40 plats à examiner'), findsOneWidget);
      expect(find.text('Attiéké au poulet braisé'), findsOneWidget);
      expect(
        find.byType(DataTable),
        width < 700 ? findsNothing : findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await capture(tester, key, 'preparation-${width.toInt()}');
      client.kitchenScope.reset();
      await tester.pump();
      expect(find.text('Attiéké au poulet braisé'), findsNothing);
      expect(
        find.text('La session ou la cuisine a changé. Revenez au catalogue.'),
        findsOneWidget,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Ouvrir'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
    testWidgets(
      'stock form at $width has no invented quantities and rejects invalid input',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 800);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final client = api(writable: true), key = GlobalKey();
        await tester.pumpWidget(
          previewApp(
            RepaintBoundary(
              key: key,
              child: CatalogPreparationDetail(api: client, row: row),
            ),
          ),
        );
        await tester.tap(find.text('Ouvrir'));
        await tester.pumpAndSettle();
        await capture(tester, key, 'detail-${width.toInt()}');
        // Allergènes facultatifs : aucune mention « non vérifiés ».
        expect(find.textContaining('non vérifiés'), findsNothing);
        final stock = find.text('Comptage ou variation de stock');
        await tester.ensureVisible(stock);
        await tester.pumpAndSettle();
        await tester.tap(stock);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Enregistrer un comptage physique'));
        await tester.pumpAndSettle();
        final button = find.text('Confirmer');
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(find.text('Champ obligatoire.'), findsNWidgets(2));
        await tester.enterText(find.byType(TextFormField).first, '1.5');
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(
          find.text('Entier entre 0 et 100000000 requis.'),
          findsOneWidget,
        );
        await capture(tester, key, 'stock-error-${width.toInt()}');
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Fermer'));
        await tester.pumpAndSettle();
        client.kitchenScope.reset();
        await tester.pump();
        expect(
          find.text('Revenez au catalogue pour relire les données.'),
          findsOneWidget,
        );
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('Ouvrir'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}

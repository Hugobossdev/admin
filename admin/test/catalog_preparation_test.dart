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
    final actualApp =
        const app.MiadounouAdminApp().build(context) as MaterialApp;
    return MaterialApp(
      theme: actualApp.theme,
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
    if (const bool.fromEnvironment('CAPTURE_PREPARATION')) {
      for (final entry in {
        'Arial': '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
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
  for (final width in [360.0, 1280.0]) {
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
        final button = find.text('Enregistrer le stock compté');
        await tester.scrollUntilVisible(
          button,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pump();
        expect(
          find.text(
            'Saisissez un nombre entier positif et un motif de comptage.',
          ),
          findsOneWidget,
        );
        await tester.enterText(find.byType(TextField).first, '1.5');
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Saisissez un nombre entier positif et un motif de comptage.',
          ),
          findsOneWidget,
        );
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -250));
        await tester.pumpAndSettle();
        await capture(tester, key, 'stock-error-${width.toInt()}');
        expect(tester.takeException(), isNull);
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

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/crm/reviews_panel.dart';
import 'package:miadounou_admin/main.dart' as app;

import 'catalog_editor_test.dart' as f;
import 'kitchens_l07_test.dart' as h;
import 'support/flutter_fonts.dart';

Future<void> captureReview(
  WidgetTester tester,
  GlobalKey key,
  String name,
) async {
  if (!const bool.fromEnvironment('CAPTURE_CORRECTIONS')) return;
  await tester.runAsync(() async {
    final img =
        await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary)
            .toImage(pixelRatio: 1);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    final file = File('docs/testing/evidence/corrections-20261101/$name.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    img.dispose();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    if (const bool.fromEnvironment('CAPTURE_CORRECTIONS')) {
      for (final name in ['Manrope', 'Arial']) {
        final loader = FontLoader(name)
          ..addFont(
            File('assets/fonts/Manrope-400.ttf')
                .readAsBytes()
                .then(ByteData.sublistView),
          );
        await loader.load();
      }
      final icons = FontLoader('MaterialIcons')
        ..addFont(
          File(materialIconsPath()).readAsBytes().then(ByteData.sublistView),
        );
      await icons.load();
    }
  });
  for (final width in [360.0, 768.0, 1280.0]) {
    testWidgets(
      'moderation preserves uncertain decision and protects context at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 850);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final writes = <http.Request>[];
        var published = false;
        final api = f.apiFor((r) async {
          if (r.method == 'POST') {
            writes.add(r);
            if (writes.length == 1) return http.Response('{}', 503);
            published = true;
            return f.ok({'id': f.p, 'version': 2, 'status': 'PUBLISHED'});
          }
          return f.ok({
            'items': published
                ? []
                : [
                    {
                      'id': f.p,
                      'orderId': f.c,
                      'rating': 4,
                      'comment': 'Livraison soignée, repas encore chaud.',
                      'status': 'PENDING',
                      'version': 1,
                    },
                  ],
            'nextCursor': null,
          });
        })..permissions = {'support.read', 'support.write'};
        final key = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: app.adminTheme(),
              home: Scaffold(body: ReviewsPanel(api: api)),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Livraison soignée, repas encore chaud.'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await captureReview(tester, key, 'reviews-queue-${width.toInt()}');
        await tester.tap(find.text('Publier'));
        await tester.pumpAndSettle();
        await tester.enterText(h.field('Motif'), 'Expérience vérifiée');
        await tester.tap(find.text('Enregistrer'));
        await tester.pumpAndSettle();
        expect(find.text('Vérifier l’enregistrement'), findsOneWidget);
        expect(published, false);
        await captureReview(tester, key, 'moderation-${width.toInt()}');
        await tester.tap(find.text('Vérifier l’enregistrement'));
        await tester.pumpAndSettle();
        expect(writes.length, 2);
        expect(writes.first.body, writes.last.body);
        expect(
          writes.first.headers['Idempotency-Key'],
          writes.last.headers['Idempotency-Key'],
        );
        expect(published, true);
        expect(find.text('Aucun avis dans cette file.'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets('read-only moderator sees no decision buttons', (tester) async {
    final api = f.apiFor(
      (r) async => f.ok({
        'items': [
          {
            'id': f.p,
            'orderId': f.c,
            'rating': 5,
            'comment': 'Merci',
            'status': 'PENDING',
            'version': 1,
          },
        ],
        'nextCursor': null,
      }),
    )..permissions = {'support.read'};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ReviewsPanel(api: api)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Publier'), findsNothing);
    expect(find.text('Refuser'), findsNothing);
  });

  Map<String, dynamic> dish({String comment = ''}) => {
    'id': f.p,
    'orderId': f.c,
    'lineId': 'a',
    'productName': 'Poulet braisé',
    'rating': 5,
    'comment': comment,
    'status': 'PENDING',
    'version': 1,
  };
  Future<void> open(WidgetTester tester, AdminApiClient api) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    api.permissions = {'support.read', 'support.write'};
    await tester.pumpWidget(
      MaterialApp(
        theme: app.adminTheme(),
        home: Scaffold(body: ReviewsPanel(api: api)),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('la file nomme le plat noté et se filtre', (tester) async {
    final targets = <String?>[];
    await open(
      tester,
      f.apiFor((r) async {
        targets.add(r.url.queryParameters['target']);
        return f.ok({
          'items': [
            dish(),
            {
              ...dish(comment: 'Livraison lente'),
              'id': f.r,
              'productName': null,
            },
          ],
          'nextCursor': null,
        });
      }),
    );
    expect(find.text('Poulet braisé'), findsOneWidget);
    expect(find.text('Commande entière'), findsOneWidget);
    expect(find.text('Sans commentaire'), findsOneWidget);
    await tester.tap(find.text('Plats'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Commandes entières'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tous les avis'));
    await tester.pumpAndSettle();
    expect(targets, [null, 'DISH', 'ORDER', null]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('une note sans commentaire se publie en un geste, sans doublon', (
    tester,
  ) async {
    final writes = <http.Request>[];
    final first = Completer<http.Response>();
    await open(
      tester,
      f.apiFor((r) async {
        if (r.method == 'POST') {
          writes.add(r);
          if (writes.length == 1) return first.future;
          return f.ok({'id': f.p, 'version': 2, 'status': 'PUBLISHED'});
        }
        return f.ok({
          'items': writes.length > 1 ? [] : [dish()],
          'nextCursor': null,
        });
      }),
    );
    await tester.tap(find.text('Publier'));
    await tester.pump();
    await tester.tap(find.text('Publier'), warnIfMissed: false);
    await tester.pump();
    expect(find.byType(AlertDialog), findsNothing);
    expect(writes, hasLength(1));
    expect(jsonDecode(writes.first.body), {
      'version': 1,
      'status': 'PUBLISHED',
      'reason': 'Note sans commentaire',
    });
    // Réponse perdue : le second essai reprend la même demande.
    first.complete(http.Response('{}', 503));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Publier'));
    await tester.pumpAndSettle();
    expect(writes, hasLength(2));
    expect(writes.last.body, writes.first.body);
    expect(
      writes.last.headers['Idempotency-Key'],
      writes.first.headers['Idempotency-Key'],
    );
    expect(find.text('Aucun avis dans cette file.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('un commentaire reste relu avant publication', (tester) async {
    await open(
      tester,
      f.apiFor(
        (r) async => f.ok({
          'items': [dish(comment: 'Très bon')],
          'nextCursor': null,
        }),
      ),
    );
    await tester.tap(find.text('Publier'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}

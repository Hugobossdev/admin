import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/orders/catalog_editor.dart';
import 'package:miadounou_admin/features/orders/catalog_image.dart';

import 'catalog_editor_test.dart' as f;

const _file = '66666666-6666-4666-8666-666666666666';
const _publicUrl =
    'https://catalog.example.test/api/v1/public/catalog/images/$_file';

final _png = PickedCatalogImage(
  name: 'garba.png',
  bytes: Uint8List.fromList([137, 80, 78, 71, 1, 2, 3]),
  mimeType: 'image/png',
);

/// Simule le Core API et le stockage signé ; enregistre chaque requête.
Future<http.Response> Function(http.Request) _backend(List<http.Request> log) =>
    (r) async {
      log.add(r);
      final path = r.url.path;
      if (path.endsWith('/admin/catalog/images/upload-url')) {
        return f.ok({
          'fileId': _file,
          'uploadUrl': 'https://storage.example.test/upload/$_file?sig=x',
          'method': 'PUT',
          'headers': {'Content-Type': 'image/png'},
          'expiresIn': 300,
        });
      }
      if (r.url.host == 'storage.example.test') return http.Response('', 200);
      if (path.endsWith('/admin/catalog/images/$_file/complete')) {
        return f.ok({'fileId': _file, 'imageUrl': _publicUrl});
      }
      return f.ok({});
    };

void main() {
  test('mime and hosted image id are recognised', () {
    expect(catalogImageMime('A.JPG'), 'image/jpeg');
    expect(catalogImageMime('b.png'), 'image/png');
    expect(catalogImageMime('c.gif'), isNull);
    expect(catalogImageId(_publicUrl), _file);
    expect(catalogImageId('https://cdn.example.test/garba.png'), isNull);
  });

  test('upload asks a slot, puts the bytes, then completes', () async {
    final log = <http.Request>[];
    final api = f.apiFor(_backend(log));
    final url = await uploadCatalogImage(api, kitchenId: f.a, image: _png);
    expect(url, _publicUrl);
    expect(log.map((r) => '${r.method} ${r.url.host}${r.url.path}'), [
      'POST api.example.test/api/v1/admin/catalog/images/upload-url',
      'PUT storage.example.test/upload/$_file',
      'POST api.example.test/api/v1/admin/catalog/images/$_file/complete',
    ]);
    expect(jsonDecode(log.first.body), {
      'kitchenId': f.a,
      'mimeType': 'image/png',
      'size': 7,
    });
    expect(log[1].bodyBytes, _png.bytes);
    expect(log[1].headers['Content-Type'], startsWith('image/png'));
  });

  test('oversized photo is refused before any request', () async {
    final log = <http.Request>[];
    final api = f.apiFor(_backend(log));
    final big = PickedCatalogImage(
      name: 'big.jpg',
      bytes: Uint8List(catalogImageMaxBytes + 1),
      mimeType: 'image/jpeg',
    );
    await expectLater(
      uploadCatalogImage(api, kitchenId: f.a, image: big),
      throwsA(isA<AdminApiException>()),
    );
    expect(log, isEmpty);
  });

  testWidgets('product editor fills the address after choosing a photo', (
    t,
  ) async {
    final log = <http.Request>[];
    final api = f.apiFor(_backend(log));
    await f.host(
      t,
      () => CatalogEditorDialog(
        api: api,
        kind: CatalogEditorKind.product,
        kitchenId: f.a,
        product: f.product,
        imagePicker: () async => _png,
      ),
    );
    final choose = find.text('Choisir une photo');
    await t.ensureVisible(choose);
    await t.tap(choose);
    await t.pumpAndSettle();
    final field = find.widgetWithText(TextFormField, 'Photo · adresse HTTPS');
    expect(t.widget<TextFormField>(field).controller!.text, _publicUrl);
    expect(
      log.where((r) => r.url.path.endsWith('/upload-url')).single.body,
      contains(f.a),
    );
  });
}

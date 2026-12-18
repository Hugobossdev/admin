import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('SEC-12 : web/_headers interdit l\'encadrement et fixe une CSP', () {
    final headers = File('web/_headers').readAsStringSync();
    expect(headers, contains("frame-ancestors 'none'"));
    expect(headers, contains('X-Frame-Options: DENY'));
    expect(headers, contains("default-src 'self'"));
    expect(headers, contains("'wasm-unsafe-eval'"));
    // index.html n'a aucun script en ligne (flutter_bootstrap.js est un fichier).
    final script = RegExp(r"script-src ([^;]*)").firstMatch(headers)!.group(1)!;
    expect(script, isNot(contains("'unsafe-inline'")));
    // Une clé de tuiles restreinte par référent doit rester utilisable.
    expect(headers, contains('Referrer-Policy: strict-origin-when-cross-origin'));
  });
}

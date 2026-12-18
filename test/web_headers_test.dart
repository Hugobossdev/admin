import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('SEC-12 : web/_headers interdit l\'encadrement et fixe une CSP', () {
    final headers = File('web/_headers').readAsStringSync();
    expect(headers, contains("frame-ancestors 'none'"));
    expect(headers, contains('X-Frame-Options: DENY'));
    expect(headers, contains("default-src 'self'"));
    expect(headers, contains("'wasm-unsafe-eval'"));
  });
}

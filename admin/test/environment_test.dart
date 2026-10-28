import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/app_environment.dart';
import 'package:miadounou_admin/main.dart' as app;

void main() {
  test('release requires TLS and debug restricts cleartext hosts', () {
    expect(AppEnvironment.isValidApiUrl('http://api.example.test/api/v1'), isFalse);
    expect(AppEnvironment.isValidApiUrl('http://127.0.0.1:3000', release: true), isFalse);
    expect(AppEnvironment.isValidApiUrl('http://10.0.2.2:3000', release: false), isTrue);
    expect(AppEnvironment.isValidApiUrl('https://api.example.test', release: true), isTrue);
  });
  test('API address comes only from the build environment', () {
    expect(AppEnvironment.apiBaseUrl, const String.fromEnvironment('API_BASE_URL'));
    expect(AppEnvironment.isValidApiUrl(''), isFalse);
    expect(AppEnvironment.isValidApiUrl('/api/v1'), isFalse);
    expect(AppEnvironment.isValidApiUrl('https://user:secret@example.test'), isFalse);
    expect(AppEnvironment.isValidApiUrl('https://api.example.test/api/v1'), isTrue);
  });

  testWidgets('missing API configuration prevents starting a live session', (tester) async {
    app.main();
    await tester.pumpAndSettle();
    expect(find.textContaining('Configuration de connexion manquante'), findsOneWidget);
  }, skip: AppEnvironment.apiConfigured);
}

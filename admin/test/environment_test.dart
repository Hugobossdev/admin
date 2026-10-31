import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/app_environment.dart';
import 'package:miadounou_admin/main.dart' as app;

void main() {
  test('release requires TLS and debug restricts cleartext hosts', () {
    expect(
      AppEnvironment.isValidApiUrl('http://api.example.test/api/v1'),
      isFalse,
    );
    expect(
      AppEnvironment.isValidApiUrl('http://127.0.0.1:3000', release: true),
      isFalse,
    );
    expect(
      AppEnvironment.isValidApiUrl('http://10.0.2.2:3000', release: false),
      isTrue,
    );
    expect(
      AppEnvironment.isValidApiUrl('https://api.example.test', release: true),
      isTrue,
    );
  });
  test('API address comes only from the build environment', () {
    expect(
      AppEnvironment.apiBaseUrl,
      const String.fromEnvironment('API_BASE_URL'),
    );
    expect(AppEnvironment.isValidApiUrl(''), isFalse);
    expect(AppEnvironment.isValidApiUrl('/api/v1'), isFalse);
    expect(
      AppEnvironment.isValidApiUrl('https://user:secret@example.test'),
      isFalse,
    );
    expect(
      AppEnvironment.isValidApiUrl('https://api.example.test/api/v1'),
      isTrue,
    );
  });

  test(
    'debug allows only the configured LAN host and release still requires TLS',
    () {
      final host = AppEnvironment.devApiHost;
      expect(host, isNotEmpty);
      expect(
        AppEnvironment.isValidApiUrl(
          'http://$host:3000/api/v1',
          release: false,
        ),
        isTrue,
      );
      expect(
        AppEnvironment.isValidApiUrl('http://$host:3000/api/v1', release: true),
        isFalse,
      );
      expect(
        AppEnvironment.isValidApiUrl(
          'http://$host.other.test/api/v1',
          release: false,
        ),
        isFalse,
      );
      expect(
        AppEnvironment.isValidApiUrl(
          'http://user:secret@$host:3000/api/v1',
          release: false,
        ),
        isFalse,
      );
      expect(
        AppEnvironment.isValidApiUrl(
          'http://$host:3000/api/v1?token=test',
          release: false,
        ),
        isFalse,
      );
      expect(
        AppEnvironment.isValidApiUrl(
          'http://$host:3000/api/v1#fragment',
          release: false,
        ),
        isFalse,
      );
    },
    skip: AppEnvironment.devApiHost.isEmpty,
  );

  testWidgets('configured API displays the login form', (tester) async {
    app.main();
    await tester.pumpAndSettle();
    expect(find.text('Email administrateur'), findsOneWidget);
    expect(find.text('Se connecter'), findsOneWidget);
    expect(
      find.textContaining('Configuration de connexion manquante'),
      findsNothing,
    );
    await tester.tap(find.text('Activer mon accès'));
    await tester.pumpAndSettle();
    expect(find.text('Ouvrir mon invitation'), findsOneWidget);
    expect(find.text('Code de remise'), findsOneWidget);
  }, skip: !AppEnvironment.apiConfigured);

  testWidgets('missing API configuration prevents starting a live session', (
    tester,
  ) async {
    app.main();
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Configuration de connexion manquante'),
      findsOneWidget,
    );
  }, skip: AppEnvironment.apiConfigured);
}

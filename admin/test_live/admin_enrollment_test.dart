import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/core/admin_security_api.dart';

// Synthetic authenticator: existing backend helper, no app crypto dependency.
Future<String> fixtureTotp(String secret) async {
  final result = await Process.run(
    'node',
    [
      '-e',
      "const {totpAt}=require('../backend/dist/src/modules/identity/identity.crypto');process.stdout.write(totpAt(process.env.SYNTHETIC_MFA,Math.floor(Date.now()/30000)));",
    ],
    environment: {'SYNTHETIC_MFA': secret},
  );
  expect(result.exitCode, 0);
  return (result.stdout as String).trim();
}

void main() {
  test('real Flutter client activates a manually invited member and revokes its session', () async {
    final env = Platform.environment;
    final base = env['MIADOUNOU_L02_API'];
    expect(
      base,
      isNotNull,
      reason: 'Run backend/scripts/verify-admin-enrollment.cjs --flutter.',
    );
    final api = AdminApiClient(baseUrl: base!);
    final email = env['MIADOUNOU_L02_EMAIL']!;
    final challenge = await api.openEnrollment(
      email,
      env['MIADOUNOU_L02_INVITATION']!,
    );
    expect(api.accessToken, isNull);
    expect(challenge.email, email);
    expect(challenge.expiresAt.isAfter(DateTime.now()), isTrue);
    final password =
        'Synthetic Dart password ${DateTime.now().microsecondsSinceEpoch}';
    final confirmation = {
      'token': challenge.token,
      'password': password,
      'totp': await fixtureTotp(challenge.secret),
    };
    await api.finishEnrollment(confirmation);
    await api.finishEnrollment(confirmation);
    expect(api.accessToken, isNull);
    await api.login(
      email: email,
      password: password,
      totp: await fixtureTotp(challenge.secret),
    );
    expect((await api.fetchCurrentUser()).role, 'ADMIN');
    await api.fetchCapabilities();
    expect(api.allows('iam.manage'), isFalse);
    final status = await api.fetchSecurity();
    expect(status.mfaConfigured, isTrue);
    expect(status.recoveryPending, isFalse);
    expect(status.enrollmentState, 'COMPLETED');
    final sessions = await api.fetchPersonalSessions();
    expect(sessions, hasLength(1));
    expect(sessions.single.current, isTrue);
    await api.revokePersonalSession(sessions.single.id);
    await expectLater(
      api.fetchCurrentUser(),
      throwsA(isA<AdminApiException>()),
    );
    expect(api.accessToken, isNull);
  });
}

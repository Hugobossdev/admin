import 'admin_api.dart';

Map<String, dynamic> securityObject(dynamic value) {
  if (value is! Map<String, dynamic>) {
    throw const AdminApiException(
      502,
      'INVALID_RESPONSE',
      'Réponse de sécurité invalide. Relis l’état du compte.',
    );
  }
  return value;
}

String securityString(Map<String, dynamic> data, String key) {
  if (data[key] is! String || (data[key] as String).isEmpty) {
    throw const AdminApiException(
      502,
      'INVALID_RESPONSE',
      'Réponse de sécurité incomplète.',
    );
  }
  return data[key] as String;
}

DateTime securityDate(Map<String, dynamic> data, String key) {
  final date = DateTime.tryParse(securityString(data, key));
  if (date == null) {
    throw const AdminApiException(
      502,
      'INVALID_RESPONSE',
      'Date de sécurité invalide.',
    );
  }
  return date;
}

class AdminEnrollmentChallenge {
  AdminEnrollmentChallenge.fromJson(dynamic value) {
    final data = securityObject(value);
    token = securityString(data, 'token');
    secret = securityString(data, 'secret');
    email = securityString(data, 'email');
    expiresAt = securityDate(data, 'expiresAt');
  }
  late final String token, secret, email;
  late final DateTime expiresAt;
}

class AdminInvitation {
  AdminInvitation.fromJson(dynamic value) {
    final data = securityObject(value);
    if (data['delivery'] != 'MANUAL') {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Mode de remise inattendu.',
      );
    }
    token = securityString(data, 'token');
    expiresAt = securityDate(data, 'expiresAt');
  }
  late final String token;
  late final DateTime expiresAt;
}

class AdminSecurityState {
  AdminSecurityState.fromJson(dynamic value) {
    final data = securityObject(value);
    if (data['mfaConfigured'] is! bool || data['recoveryPending'] is! bool) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'État de sécurité incomplet.',
      );
    }
    mfaConfigured = data['mfaConfigured'] as bool;
    recoveryPending = data['recoveryPending'] as bool;
    final row = data['enrollment'];
    if (row != null) {
      final record = securityObject(row);
      enrollmentState = securityString(record, 'state');
      expiresAt = securityDate(record, 'expiresAt');
    }
  }
  late final bool mfaConfigured, recoveryPending;
  String? enrollmentState;
  DateTime? expiresAt;
}

class AdminPersonalSession {
  AdminPersonalSession.fromJson(dynamic value) {
    final data = securityObject(value);
    id = securityString(data, 'id');
    createdAt = securityDate(data, 'createdAt');
    updatedAt = securityDate(data, 'updatedAt');
    expiresAt = securityDate(data, 'expiresAt');
    if (data['current'] is! bool) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Session non identifiée.',
      );
    }
    current = data['current'] as bool;
  }
  late final String id;
  late final DateTime createdAt, updatedAt, expiresAt;
  late final bool current;
}

extension AdminSecurityApi on AdminApiClient {
  Future<AdminSecurityState> fetchSecurity({String? memberId}) async =>
      AdminSecurityState.fromJson(
        await get(
          memberId == null
              ? '/admin/auth/security'
              : '/admin/staff/$memberId/security',
          authenticated: true,
        ),
      );
  Future<AdminInvitation> issueEnrollment(
    String memberId,
    Map<String, dynamic> body,
  ) async => AdminInvitation.fromJson(
    await post(
      '/admin/staff/$memberId/enrollment',
      body: body,
      authenticated: true,
    ),
  );
  Future<void> cancelEnrollment(
    String memberId,
    Map<String, dynamic> body,
  ) async {
    final data = securityObject(
      await post(
        '/admin/staff/$memberId/enrollment/cancel',
        body: body,
        authenticated: true,
      ),
    );
    if (data['cancelled'] != true) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Annulation non confirmée.',
      );
    }
  }

  Future<AdminEnrollmentChallenge> openEnrollment(
    String email,
    String token,
  ) async => AdminEnrollmentChallenge.fromJson(
    await post(
      '/admin/auth/enrollment/open',
      body: {'email': email, 'token': token},
    ),
  );
  Future<AdminEnrollmentChallenge> rotateMfa(
    String password,
    String totp,
  ) async => AdminEnrollmentChallenge.fromJson(
    await post(
      '/admin/auth/mfa/rotation',
      authenticated: true,
      body: {'password': password, 'totp': totp},
    ),
  );
  Future<void> finishEnrollment(Map<String, dynamic> body) async {
    final data = securityObject(
      await post('/admin/auth/enrollment/finish', body: body),
    );
    if (data['enrolled'] != true) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Activation non confirmée.',
      );
    }
  }

  Future<List<AdminPersonalSession>> fetchPersonalSessions() async {
    final rows = await get('/auth/sessions', authenticated: true);
    if (rows is! List) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Liste des sessions invalide.',
      );
    }
    return rows.map(AdminPersonalSession.fromJson).toList();
  }

  Future<void> revokePersonalSession(String id) async {
    final data = securityObject(
      await delete('/auth/sessions/$id', authenticated: true),
    );
    if (data['success'] != true) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Révocation non confirmée.',
      );
    }
  }
}

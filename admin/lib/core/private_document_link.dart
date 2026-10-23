import 'admin_api.dart';

class PrivateDocumentLink {
  PrivateDocumentLink(this.uri, this.expiresAt);
  final Uri uri;
  final DateTime expiresAt;
  bool get expired => !DateTime.now().isBefore(expiresAt);
}

extension AdminPrivateDocuments on AdminApiClient {
  Future<PrivateDocumentLink> driverDocument(
    String driverId,
    String fileId,
  ) async {
    if (!allows('drivers.write')) {
      throw const AdminApiException(
        403,
        'FORBIDDEN',
        'Permission de vérification des dossiers requise.',
      );
    }
    // Start the lifetime before the request so network time never extends it.
    final started = DateTime.now();
    final data = await get(
      '/admin/drivers/${Uri.encodeComponent(driverId)}/documents/${Uri.encodeComponent(fileId)}/download-url',
      authenticated: true,
    );
    return parsePrivateDocumentLink(data, started);
  }
}

PrivateDocumentLink parsePrivateDocumentLink(dynamic data, DateTime started) {
  final uri = data is Map && data['url'] is String
      ? Uri.tryParse(data['url'])
      : null;
  final seconds = data is Map ? data['expiresIn'] : null;
  if (uri == null ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      !(uri.scheme == 'https' ||
          uri.scheme == 'http' &&
              ['localhost', '127.0.0.1', '[::1]'].contains(uri.host)) ||
      seconds is! int ||
      seconds < 1 ||
      seconds > 120) {
    throw const AdminApiException(
      502,
      'INVALID_DOCUMENT_LINK',
      'Lien privé invalide. Réessaie la consultation.',
    );
  }
  return PrivateDocumentLink(uri, started.add(Duration(seconds: seconds)));
}

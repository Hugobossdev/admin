import 'package:http/http.dart' as http;

import 'admin_api.dart';
import 'private_document_link.dart';
import 'proof_file.dart';

void _permission(AdminApiClient api) {
  if (!api.allows('finance.payout') || api.accessToken == null) {
    throw const AdminApiException(
      403,
      'FORBIDDEN',
      'Permission de règlement requise.',
    );
  }
}

bool _safe(Uri? uri) =>
    uri != null &&
    uri.hasAuthority &&
    uri.userInfo.isEmpty &&
    (uri.scheme == 'https' ||
        uri.scheme == 'http' &&
            ['localhost', '127.0.0.1', '[::1]'].contains(uri.host));

class PayoutProofUpload {
  PayoutProofUpload(this.fileId, this.uri, this.mimeType, this.expiresAt);
  final String fileId, mimeType;
  final Uri uri;
  final DateTime expiresAt;
}

extension AdminPayoutProofs on AdminApiClient {
  Future<PayoutProofUpload> preparePayoutProof(
    String id,
    ProofFile file,
  ) async {
    _permission(this);
    file.validate();
    final started = DateTime.now();
    final data = await post(
      '/admin/finance/payouts/${Uri.encodeComponent(id)}/proofs/upload-url',
      authenticated: true,
      body: {'mimeType': file.mimeType, 'size': file.bytes.length},
    );
    final uri = data is Map && data['uploadUrl'] is String
        ? Uri.tryParse(data['uploadUrl'])
        : null;
    if (data is! Map ||
        !_safe(uri) ||
        data['method'] != 'PUT' ||
        data['fileId'] is! String ||
        data['headers'] is! Map ||
        data['headers']['Content-Type'] != file.mimeType ||
        data['expiresIn'] is! int ||
        data['expiresIn'] < 1 ||
        data['expiresIn'] > 300) {
      throw const AdminApiException(
        502,
        'INVALID_UPLOAD',
        'Accès au dépôt invalide.',
      );
    }
    return PayoutProofUpload(
      data['fileId'],
      uri!,
      file.mimeType,
      started.add(Duration(seconds: data['expiresIn'])),
    );
  }

  Future<String> completePayoutProof(String id, String fileId) async {
    _permission(this);
    final data = await post(
      '/admin/finance/payouts/${Uri.encodeComponent(id)}/proofs/${Uri.encodeComponent(fileId)}/complete',
      authenticated: true,
    );
    if (data is! Map ||
        data['id'] != fileId ||
        data['kind'] != 'PAYOUT_PROOF' ||
        data['verifiedAt'] is! String ||
        DateTime.tryParse(data['verifiedAt']) == null) {
      throw const AdminApiException(
        502,
        'INVALID_PROOF',
        'Justificatif non vérifié.',
      );
    }
    return fileId;
  }

  Future<PrivateDocumentLink> payoutProofLink(String id, String fileId) async {
    _permission(this);
    final started = DateTime.now();
    final data = await get(
      '/admin/finance/payouts/${Uri.encodeComponent(id)}/proofs/${Uri.encodeComponent(fileId)}/download-url',
      authenticated: true,
    );
    return parsePrivateDocumentLink(data, started);
  }
}

/// A separate unauthenticated client prevents bearer tokens reaching S3.
Future<void> putPayoutProof(
  PayoutProofUpload upload,
  ProofFile file, {
  http.Client? client,
}) async {
  file.validate();
  if (!_safe(upload.uri) ||
      file.mimeType != upload.mimeType ||
      !DateTime.now().isBefore(upload.expiresAt)) {
    throw const AdminApiException(
      400,
      'EXPIRED_UPLOAD',
      'Accès au dépôt expiré. Sélectionne à nouveau le fichier.',
    );
  }
  final transport = client ?? http.Client();
  try {
    final response = await transport
        .send(
          http.Request('PUT', upload.uri)
            ..followRedirects = false
            ..headers['Content-Type'] = file.mimeType
            ..bodyBytes = file.bytes,
        )
        .timeout(const Duration(seconds: 60));
    await response.stream.drain<void>().timeout(const Duration(seconds: 60));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw const AdminApiException(
        502,
        'PROOF_UPLOAD_FAILED',
        'Dépôt du justificatif refusé. Sélectionne à nouveau le fichier.',
      );
    }
  } finally {
    if (client == null) transport.close();
  }
}

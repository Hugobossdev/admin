import 'dart:convert';
import 'dart:typed_data';

import 'admin_api.dart';

class DispatchPosition {
  DispatchPosition(this.driverId, this.recordedAt, this.expiresAt);
  final String driverId;
  final DateTime recordedAt, expiresAt;
  bool get fresh =>
      expiresAt.isAfter(DateTime.now()) && !recordedAt.isAfter(DateTime.now());
}

class DispatchTracking {
  DispatchTracking(this.state, this.position);
  final String state;
  final DispatchPosition? position;
  static final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    caseSensitive: false,
  );
  factory DispatchTracking.parse(dynamic data) {
    const states = {
      'FRESH',
      'INACTIVE',
      'NOT_AUTHORIZED',
      'UNAVAILABLE',
      'STALE',
    };
    if (data is! Map || !states.contains(data['state'])) {
      throw const FormatException('Suivi GPS invalide.');
    }
    if (data['state'] != 'FRESH') {
      if (data['point'] != null) {
        throw const FormatException('Position non autorisée.');
      }
      return DispatchTracking(data['state'] as String, null);
    }
    final p = data['point'];
    if (p is! Map ||
        p['driverId'] is! String ||
        !_uuid.hasMatch(p['driverId'] as String)) {
      throw const FormatException('Position invalide.');
    }
    final lat = p['latitude'], lng = p['longitude'];
    if (lat is! num ||
        lng is! num ||
        !lat.isFinite ||
        !lng.isFinite ||
        lat.abs() > 90 ||
        lng.abs() > 180) {
      throw const FormatException('Coordonnées invalides.');
    }
    final recorded = DateTime.tryParse('${p['recordedAt']}'),
        expires = DateTime.tryParse('${p['expiresAt']}');
    if (recorded == null ||
        expires == null ||
        !expires.isAfter(recorded) ||
        expires.difference(recorded) > const Duration(seconds: 90)) {
      throw const FormatException('Date GPS invalide.');
    }
    return DispatchTracking(
      'FRESH',
      DispatchPosition(p['driverId'] as String, recorded, expires),
    );
  }
}

class DispatchMapImage {
  DispatchMapImage(this.bytes);
  final Uint8List bytes;
  factory DispatchMapImage.parse(dynamic data, DispatchPosition position) {
    if (data is! Map ||
        DateTime.tryParse('${data['recordedAt']}') != position.recordedAt ||
        DateTime.tryParse('${data['expiresAt']}') != position.expiresAt ||
        !position.fresh) {
      throw const FormatException(
        'La position a changé ou expiré. Actualise le suivi.',
      );
    }
    final uri = data['imageDataUrl'];
    const prefix = 'data:image/png;base64,';
    if (uri is! String || !uri.startsWith(prefix) || uri.length > 2800000) {
      throw const FormatException('Carte invalide.');
    }
    final bytes = base64Decode(uri.substring(prefix.length));
    if (bytes.length < 8 || bytes.length > 2 * 1024 * 1024 || !_png(bytes)) {
      throw const FormatException('Image de carte invalide.');
    }
    return DispatchMapImage(bytes);
  }
}

bool _png(Uint8List bytes) {
  if (bytes.length < 24) return false;
  const signature = [137, 80, 78, 71, 13, 10, 26, 10];
  for (var i = 0; i < 8; i++) {
    if (bytes[i] != signature[i]) return false;
  }
  final data = ByteData.sublistView(bytes);
  final width = data.getUint32(16), height = data.getUint32(20);
  return width > 0 && height > 0 && width <= 2048 && height <= 2048;
}

extension AdminDispatchTrackingApi on AdminApiClient {
  void _trackingAllowed() {
    if (!allows('dispatch.read')) {
      throw const AdminApiException(
        403,
        'FORBIDDEN',
        'Accès au suivi interdit.',
      );
    }
  }

  Future<DispatchTracking> fetchDispatchTracking(String id) async {
    _trackingAllowed();
    return DispatchTracking.parse(
      await get(
        '/admin/dispatch/jobs/${Uri.encodeComponent(id)}/tracking',
        authenticated: true,
      ),
    );
  }

  Future<DispatchMapImage> fetchDispatchMap(
    String id,
    DispatchPosition point,
  ) async {
    _trackingAllowed();
    return DispatchMapImage.parse(
      await get(
        '/admin/dispatch/jobs/${Uri.encodeComponent(id)}/map',
        authenticated: true,
      ),
      point,
    );
  }
}

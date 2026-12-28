// Shared verbatim between Dely and Admin (lib/core/maps/google_tile_map.dart):
// keep both copies identical. Express has its own variant with a draggable pin.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

/// Google Map Tiles API settings. The key ships in the app: restrict it to
/// Map Tiles API in Google Cloud and never use the server key here.
class MapsConfig {
  static const apiKey = String.fromEnvironment('GOOGLE_MAPS_API_KEY');
  static const tilesBaseUrl = String.fromEnvironment(
    'GOOGLE_MAPS_TILES_BASE_URL',
  );
  static const region = String.fromEnvironment('GOOGLE_MAPS_REGION');

  static bool validApiKey(String key) =>
      RegExp(r'^[A-Za-z0-9_-]{30,}$').hasMatch(key);
  static bool validRegion(String value) =>
      RegExp(r'^[A-Z]{2}$').hasMatch(value);
  static bool validBaseUrl(String value, {bool release = kReleaseMode}) {
    final uri = Uri.tryParse(value);
    return uri != null &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        !uri.hasQuery &&
        !uri.hasFragment &&
        (uri.scheme == 'https' || (!release && uri.scheme == 'http'));
  }

  static bool get enabled =>
      validApiKey(apiKey) && validRegion(region) && validBaseUrl(tilesBaseUrl);
  static String get _base => tilesBaseUrl.replaceFirst(RegExp(r'/+$'), '');
  static Uri get sessionUri =>
      Uri.parse('$_base/v1/createSession')
          .replace(queryParameters: {'key': apiKey});
  static String tileUrl(String session) =>
      '$_base/v1/2dtiles/{z}/{x}/{y}?session=${Uri.encodeQueryComponent(session)}&key=$apiKey';
  static Uri viewportUri(
    String session, {
    required int zoom,
    required double north,
    required double south,
    required double east,
    required double west,
  }) => Uri.parse('$_base/tile/v1/viewport').replace(
    queryParameters: {
      'session': session,
      'key': apiKey,
      'zoom': '$zoom',
      'north': '$north',
      'south': '$south',
      'east': '$east',
      'west': '$west',
    },
  );
}

/// Decodes a Google encoded polyline (precision 5).
List<LatLng> decodePolyline(String encoded) {
  final points = <LatLng>[];
  var index = 0, lat = 0, lng = 0;
  int read() {
    var result = 0, shift = 0, b = 0;
    do {
      if (index >= encoded.length || shift > 30) {
        throw const FormatException('Itinéraire invalide');
      }
      b = encoded.codeUnitAt(index++) - 63;
      if (b < 0 || b > 63) throw const FormatException('Itinéraire invalide');
      result |= (b & 31) << shift;
      shift += 5;
    } while (b >= 32);
    // Not ~(result >> 1): on the web, Dart bitwise operators are unsigned
    // 32-bit, so ~ turned every negative step into ~42 950° and broke the map.
    return (result & 1) != 0 ? -(result >> 1) - 1 : result >> 1;
  }

  while (index < encoded.length) {
    lat += read();
    lng += read();
    points.add(LatLng(lat / 1e5, lng / 1e5));
  }
  return points;
}

/// Google raster tiles in flutter_map, with the mandatory Google attribution.
class GoogleTileMap extends StatefulWidget {
  const GoogleTileMap({
    super.key,
    required this.controller,
    required this.center,
    this.zoom = 14,
    this.markers = const [],
    this.routePoints = const [],
    this.onTap,
    this.onReady,
  });

  final MapController controller;
  final LatLng center;
  final double zoom;
  final List<Marker> markers;
  final List<LatLng> routePoints;
  final ValueChanged<LatLng>? onTap;
  final VoidCallback? onReady;

  @override
  State<GoogleTileMap> createState() => _GoogleTileMapState();
}

class _GoogleTileMapState extends State<GoogleTileMap> {
  // One tile session for the whole app (valid about two weeks); reset on retry.
  static Future<String>? _session;
  bool _tileError = false;
  int _retry = 0;
  String _copyright = '© Google';
  Timer? _copyrightTimer;

  static Future<String> _createSession() async {
    final response = await http
        .post(
          MapsConfig.sessionUri,
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'mapType': 'roadmap',
            'language': 'fr',
            'region': MapsConfig.region,
            'scale': 'scaleFactor2x',
            'highDpi': true,
          }),
        )
        .timeout(const Duration(seconds: 10));
    final session = response.statusCode == 200
        ? (jsonDecode(response.body) as Map)['session']
        : null;
    if (session is! String || session.isEmpty) {
      // Never include the response or URL: they may echo the key.
      throw Exception('Carte indisponible.');
    }
    return session;
  }

  void _retrySession() => setState(() {
    _session = null;
    _tileError = false;
    _retry++;
  });

  // Google requires the copyright of the displayed viewport.
  void _scheduleCopyright(String session) {
    _copyrightTimer?.cancel();
    _copyrightTimer = Timer(const Duration(milliseconds: 600), () async {
      if (!mounted) return;
      try {
        final camera = widget.controller.camera;
        final bounds = camera.visibleBounds;
        final response = await http
            .get(
              MapsConfig.viewportUri(
                session,
                zoom: camera.zoom.round().clamp(0, 22),
                north: bounds.north,
                south: bounds.south,
                east: bounds.east,
                west: bounds.west,
              ),
            )
            .timeout(const Duration(seconds: 10));
        final text = response.statusCode == 200
            ? (jsonDecode(response.body) as Map)['copyright']
            : null;
        if (mounted && text is String && text.isNotEmpty) {
          setState(() => _copyright = text);
        }
      } catch (_) {
        // Keep the previous attribution; the map itself stays usable.
      }
    });
  }

  @override
  void dispose() {
    _copyrightTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!MapsConfig.enabled) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(12),
          child: Text(
            'Carte non configurée (clé Google Maps absente).',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return FutureBuilder<String>(
      future: _session ??= _createSession(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: TextButton.icon(
              onPressed: _retrySession,
              icon: const Icon(Icons.refresh),
              label: const Text('Carte indisponible. Réessayer'),
            ),
          );
        }
        final session = snapshot.data;
        if (session == null) {
          return const Center(child: CircularProgressIndicator());
        }
        return _map(context, session);
      },
    );
  }

  Widget _map(BuildContext context, String session) {
    const label = TextStyle(fontSize: 11, color: Colors.black87);
    return Stack(
      children: [
        FlutterMap(
          mapController: widget.controller,
          options: MapOptions(
            initialCenter: widget.center,
            initialZoom: widget.zoom,
            maxZoom: 20,
            onMapReady: () {
              widget.onReady?.call();
              _scheduleCopyright(session);
            },
            onPositionChanged: (_, _) => _scheduleCopyright(session),
            onTap: widget.onTap == null
                ? null
                : (_, point) => widget.onTap!(point),
          ),
          children: [
            TileLayer(
              key: ValueKey(_retry),
              urlTemplate: MapsConfig.tileUrl(session),
              userAgentPackageName: 'com.miadounou',
              maxNativeZoom: 22,
              errorTileCallback: (_, _, _) {
                if (!_tileError && mounted) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) setState(() => _tileError = true);
                  });
                }
              },
            ),
            if (widget.routePoints.isNotEmpty)
              PolylineLayer(
                polylines: [
                  Polyline(
                    points: widget.routePoints,
                    color: Theme.of(context).colorScheme.primary,
                    strokeWidth: 5,
                  ),
                ],
              ),
            MarkerLayer(markers: widget.markers),
          ],
        ),
        Positioned(
          left: 4,
          bottom: 4,
          child: Container(
            color: Colors.white.withValues(alpha: 0.92),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            // Google allows the text mark when the logo is not used.
            child: const Text(
              'Google Maps',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Colors.black87,
              ),
            ),
          ),
        ),
        Positioned(
          right: 0,
          bottom: 0,
          child: Container(
            color: Colors.white.withValues(alpha: 0.92),
            padding: const EdgeInsets.all(4),
            child: Text(_copyright, style: label),
          ),
        ),
        if (_tileError)
          Positioned(
            top: 4,
            left: 4,
            right: 4,
            child: Material(
              color: Colors.white,
              child: TextButton.icon(
                onPressed: _retrySession,
                icon: const Icon(Icons.refresh),
                label: const Text('Carte indisponible. Réessayer'),
              ),
            ),
          ),
      ],
    );
  }
}

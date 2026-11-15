import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../core/admin_api.dart';
import '../../core/maps/google_tile_map.dart';
import 'dispatch_labels.dart';

LatLng? _latLng(Object? value) {
  if (value is! Map) return null;
  final lat = value['lat'], lng = value['lng'];
  return lat is num &&
          lng is num &&
          lat.isFinite &&
          lng.isFinite &&
          lat.abs() <= 90 &&
          lng.abs() <= 180
      ? LatLng(lat.toDouble(), lng.toDouble())
      : null;
}

class DispatchMapDelivery {
  const DispatchMapDelivery(
    this.id,
    this.status,
    this.destination,
    this.driver,
  );
  final String id, status;
  final LatLng? destination, driver;
}

/// Parsed `GET /admin/dispatch/map`: malformed rows and points are dropped.
class DispatchMapData {
  const DispatchMapData(this.kitchens, this.deliveries);
  final List<({String name, LatLng point})> kitchens;
  final List<DispatchMapDelivery> deliveries;

  factory DispatchMapData.fromJson(Object? json) {
    final data = json is Map ? json : const {};
    final kitchens = data['kitchens'], deliveries = data['deliveries'];
    return DispatchMapData(
      [
        if (kitchens is List)
          for (final k in kitchens)
            if (_latLng(k) case final point?)
              (name: '${(k as Map)['name'] ?? 'Cuisine'}', point: point),
      ],
      [
        if (deliveries is List)
          for (final d in deliveries)
            if (d is Map && d['id'] is String)
              DispatchMapDelivery(
                d['id'] as String,
                '${d['status']}',
                _latLng(d['destination']),
                _latLng(d['driver']),
              ),
      ],
    );
  }

  int get located => deliveries.where((d) => d.driver != null).length;
  List<LatLng> get points => [
    for (final k in kitchens) k.point,
    for (final d in deliveries) ...[?d.driver, ?d.destination],
  ];
}

/// Live overview of running deliveries. A driver appears only when the server
/// returns a fresh, authorised position; nothing is cached between refreshes.
class DispatchMapPanel extends StatefulWidget {
  const DispatchMapPanel({super.key, required this.api, required this.onOpen});

  final AdminApiClient api;
  final ValueChanged<String> onOpen;

  @override
  State<DispatchMapPanel> createState() => _DispatchMapPanelState();
}

class _DispatchMapPanelState extends State<DispatchMapPanel> {
  final _map = MapController();
  Timer? _timer;
  DispatchMapData? _data;
  DateTime? _updatedAt;
  bool _failed = false, _ready = false, _fitted = false;

  @override
  void initState() {
    super.initState();
    if (!MapsConfig.enabled) return;
    widget.api.kitchenScope.addListener(_scopeChanged);
    unawaited(_load());
    _timer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => unawaited(_load()),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.api.kitchenScope.removeListener(_scopeChanged);
    _map.dispose();
    super.dispose();
  }

  void _scopeChanged() {
    // Never keep another kitchen's positions on screen.
    setState(() {
      _data = null;
      _fitted = false;
    });
    unawaited(_load());
  }

  Future<void> _load() async {
    final scope = widget.api.kitchenScope;
    final revision = scope.revision;
    final selected = scope.selectedId;
    try {
      final json = await widget.api.get(
        '/admin/dispatch/map${selected == null ? '' : '?kitchenId=$selected'}',
        authenticated: true,
      );
      if (!mounted || revision != scope.revision) return;
      setState(() {
        _data = DispatchMapData.fromJson(json);
        _updatedAt = DateTime.now();
        _failed = false;
      });
      _fit();
    } catch (_) {
      if (!mounted || revision != scope.revision) return;
      // A failed refresh must not leave outdated driver positions displayed.
      setState(() {
        _data = null;
        _failed = true;
      });
    }
  }

  void _fit() {
    final points = _data?.points ?? const <LatLng>[];
    if (!_ready || _fitted || points.isEmpty) return;
    _fitted = true;
    if (points.length == 1) {
      _map.move(points.first, 14);
    } else {
      _map.fitCamera(
        CameraFit.coordinates(
          coordinates: points,
          padding: const EdgeInsets.all(48),
          maxZoom: 16,
        ),
      );
    }
  }

  Marker _marker(
    LatLng point,
    IconData icon,
    String label,
    Color color, {
    VoidCallback? onTap,
  }) => Marker(
    point: point,
    width: 44,
    height: 44,
    child: Tooltip(
      message: label,
      child: Semantics(
        label: label,
        button: onTap != null,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: CircleAvatar(
            backgroundColor: Colors.white,
            child: Icon(icon, color: color),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (!MapsConfig.enabled) return const SizedBox.shrink();
    final data = _data;
    final scheme = Theme.of(context).colorScheme;
    final points = data?.points ?? const <LatLng>[];
    final time = _updatedAt == null
        ? ''
        : ' · mise à jour ${TimeOfDay.fromDateTime(_updatedAt!).format(context)}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _failed
                ? 'Carte des livraisons indisponible. Nouvel essai dans 15 secondes.'
                : data == null
                ? 'Chargement de la carte des livraisons…'
                : '${data.deliveries.length} livraison(s) en cours · ${data.located} livreur(s) localisé(s)$time',
          ),
          const Text(
            'Un livreur n’apparaît que s’il a consenti au suivi et si sa position date de moins de 90 secondes.',
          ),
          const SizedBox(height: 8),
          if (data != null && points.isEmpty)
            const Text('Aucun repère GPS à afficher pour ce périmètre.')
          else if (data != null)
            SizedBox(
              height: 360,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: GoogleTileMap(
                  controller: _map,
                  center: points.first,
                  zoom: 13,
                  onReady: () {
                    _ready = true;
                    _fit();
                  },
                  markers: [
                    for (final k in data.kitchens)
                      _marker(
                        k.point,
                        Icons.storefront,
                        'Cuisine : ${k.name}',
                        scheme.tertiary,
                      ),
                    for (final d in data.deliveries) ...[
                      if (d.destination != null)
                        _marker(
                          d.destination!,
                          Icons.location_on,
                          'Client · ${dispatchLabel(d.status)}',
                          scheme.error,
                          onTap: () => widget.onOpen(d.id),
                        ),
                      if (d.driver != null)
                        _marker(
                          d.driver!,
                          Icons.delivery_dining,
                          'Livreur · ${dispatchLabel(d.status)}',
                          scheme.primary,
                          onTap: () => widget.onOpen(d.id),
                        ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

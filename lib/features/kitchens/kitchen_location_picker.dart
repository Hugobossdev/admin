import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../core/maps/google_tile_map.dart';

/// Lets the administrator place the kitchen's pickup pin by tapping the map.
/// Returns the chosen point, or null when cancelled.
Future<LatLng?> pickKitchenLocation(BuildContext context, LatLng? initial) =>
    showDialog<LatLng>(
      context: context,
      builder: (_) => _KitchenLocationPicker(initial: initial),
    );

class _KitchenLocationPicker extends StatefulWidget {
  const _KitchenLocationPicker({this.initial});
  final LatLng? initial;

  @override
  State<_KitchenLocationPicker> createState() => _KitchenLocationPickerState();
}

class _KitchenLocationPickerState extends State<_KitchenLocationPicker> {
  final _map = MapController();
  late LatLng? _point = widget.initial;

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Position de la cuisine'),
    content: SizedBox(
      width: 640,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Zoome puis touche la carte à l’endroit du retrait. Les livreurs seront guidés vers ce repère.',
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 380,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: GoogleTileMap(
                controller: _map,
                center: _point ?? const LatLng(0, 0),
                zoom: _point == null ? 2 : 16,
                onTap: (point) => setState(() => _point = point),
                markers: [
                  if (_point != null)
                    Marker(
                      point: _point!,
                      width: 48,
                      height: 48,
                      child: Icon(
                        Icons.location_on,
                        size: 42,
                        color: Theme.of(context).colorScheme.error,
                        semanticLabel: 'Position de la cuisine',
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _point == null
                ? 'Aucun repère choisi.'
                : 'Repère : ${_point!.latitude.toStringAsFixed(6)}, ${_point!.longitude.toStringAsFixed(6)}',
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(
        onPressed: _point == null ? null : () => Navigator.pop(context, _point),
        child: const Text('Utiliser ce repère'),
      ),
    ],
  );
}

import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/maps/google_tile_map.dart';
import 'package:miadounou_admin/features/dispatch/dispatch_map_panel.dart';

void main() {
  test(
    'negative polyline steps stay valid coordinates (web-safe decoding)',
    () {
      // Real 45 m route in Abidjan (west longitudes); the old ~ decoding gave
      // ~42 950° on the web.
      final points = decodePolyline('{bn_@hbpWZ?Cr@');
      expect(points.first.latitude, closeTo(5.3203, 1e-6));
      expect(points.first.longitude, closeTo(-4.01973, 1e-6));
      expect(points.last.longitude, closeTo(-4.01999, 1e-6));
    },
  );

  test('dispatch map keeps valid points and drops malformed ones', () {
    final data = DispatchMapData.fromJson({
      'kitchens': [
        {'id': 'k1', 'name': 'Cocody', 'lat': 5.35, 'lng': -4.01},
        {'id': 'k2', 'name': 'Sans repère', 'lat': null, 'lng': null},
      ],
      'deliveries': [
        {
          'id': 'a',
          'status': 'TO_DROPOFF',
          'destination': {'lat': 5.36, 'lng': -3.97},
          'driver': {
            'lat': 5.355,
            'lng': -3.99,
            'recordedAt': '2026-11-15T10:00:00Z',
          },
        },
        {
          'id': 'b',
          'status': 'ASSIGNED',
          'destination': {'lat': 120, 'lng': 0},
          'driver': null,
        },
        {'status': 'ASSIGNED'},
        'invalid',
      ],
    });
    expect(data.kitchens.single.name, 'Cocody');
    expect(data.deliveries.map((d) => d.id), ['a', 'b']);
    expect(data.located, 1);
    expect(data.deliveries.last.destination, isNull);
    expect(data.points.length, 3);
    final empty = DispatchMapData.fromJson('unexpected');
    expect(empty.deliveries, isEmpty);
    expect(empty.points, isEmpty);
  });

  test(
    'maps stay disabled without a valid key, region and HTTPS tile host',
    () {
      expect(MapsConfig.enabled, isFalse);
      expect(MapsConfig.validApiKey('AIza&session=x${'a' * 30}'), isFalse);
      expect(MapsConfig.validRegion('ci'), isFalse);
      expect(
        MapsConfig.validBaseUrl('http://tile.example.test', release: true),
        isFalse,
      );
      expect(
        MapsConfig.validBaseUrl('https://tile.googleapis.com', release: true),
        isTrue,
      );
    },
  );
}

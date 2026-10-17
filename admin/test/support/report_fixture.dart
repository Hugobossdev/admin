// Explicit HTTP test fixture, not a client-side business timezone calculator.
Map<String, dynamic> reportFixture(Uri uri) {
  final range = uri.queryParameters['range'] ?? 'custom';
  final from =
      uri.queryParameters['from'] ??
      switch (range) {
        '7d' => '2026-10-08T23:00:00.000Z',
        '90d' => '2026-07-17T23:00:00.000Z',
        'today' => '2026-10-14T23:00:00.000Z',
        _ => '2026-09-15T23:00:00.000Z',
      };
  final to = uri.queryParameters['to'] ?? '2026-10-15T12:00:00.000Z';
  return {
    'period': {
      'from': from,
      'to': to,
      'timeZone': 'Africa/Lagos',
      'range': range,
      'label': 'Période simulée ($range) · Africa/Lagos',
    },
    'generatedAt': '2026-10-15T12:00:01.000Z',
  };
}

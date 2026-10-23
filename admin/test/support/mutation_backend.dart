import 'dart:convert';

import 'package:http/http.dart' as http;

/// Explicit in-memory Core API double; no database or payment provider is used.
class MutationBackend {
  MutationBackend(this.native);
  final Future<http.Response> Function(http.Request) native;
  final Map<String, Map<String, dynamic>> rows = {};
  final List<String> events = [];
  bool loseResponse = false;
  bool unavailable = false;
  http.Response ok(dynamic data) => http.Response(
    jsonEncode({'data': data}),
    200,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
  Future<http.Response> call(http.Request request) async {
    final path = request.url.path;
    if (!path.contains('/mutation-intents')) return native(request);
    events.add('${request.method} $path');
    if (request.method == 'POST' && path.endsWith('/mutation-intents')) {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final key = body['key'] as String;
      rows.putIfAbsent(key, () => {...body, 'state': 'PREPARED'});
      return ok(rows[key]);
    }
    if (request.method == 'GET' && path.endsWith('/mutation-intents')) {
      return ok({'items': rows.values.toList(), 'total': rows.length});
    }
    final parts = path.split('/');
    final key = parts[parts.indexOf('mutation-intents') + 1];
    final row = rows[key];
    if (row == null) return http.Response('{}', 404);
    if (request.method == 'GET') return ok(row);
    if (path.endsWith('/acknowledge')) {
      rows.remove(key);
      return ok({'acknowledged': true});
    }
    if (path.endsWith('/abandon')) {
      row['state'] = 'FAILED';
      return ok(row);
    }
    if (unavailable) {
      row['state'] = 'UNKNOWN';
      return http.Response('{}', 503);
    }
    if (row['state'] != 'CONFIRMED') {
      final op = row['operation'] as String;
      final id = row['resourceId'];
      final endpoint = switch (op) {
        'order.refund' => 'orders/$id/refund',
        'order.cancel' => 'orders/$id/cancel',
        'ingredient.adjust' => 'ingredients/$id/adjustments',
        'purchase.create' => 'purchase-orders',
        'kds.start' => 'kds/tickets/$id/start',
        'kds.complete' => 'kds/tickets/$id/complete',
        'kds.checklist' => 'kds/tickets/$id/checklist',
        _ => throw StateError('Unsupported explicit mutation double: $op'),
      };
      final forwarded =
          http.Request(
              'POST',
              request.url.replace(path: '/api/v1/admin/$endpoint'),
            )
            ..headers.addAll(request.headers)
            ..body = jsonEncode(row['payload']);
      final response = await native(forwarded);
      if (response.statusCode >= 400) {
        if (response.statusCode < 500) {
          row['state'] = 'FAILED';
          row['lastStatus'] = response.statusCode;
        }
        return response;
      }
      row['result'] =
          (jsonDecode(response.body) as Map<String, dynamic>)['data'];
      row['state'] = 'CONFIRMED';
    }
    if (loseResponse) {
      loseResponse = false;
      return http.Response('{}', 503);
    }
    return ok(row);
  }
}

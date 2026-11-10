import 'dart:convert';

import 'package:http/http.dart' as http;

/// L'éditeur de configuration lit le référentiel des allergènes à l'ouverture.
/// Les tests qui comptent leurs requêtes reçoivent un référentiel vide sans
/// que cette lecture n'atteigne leur gestionnaire.
Future<http.Response> Function(http.Request) withEmptyAllergenReference(
  Future<http.Response> Function(http.Request) handler,
) => (request) async {
  if (request.method == 'GET' &&
      request.url.path.endsWith('/admin/allergens')) {
    return http.Response(
      jsonEncode({
        'data': {
          'items': [],
          'total': 0,
          'page': 1,
          'limit': 100,
          'hasMore': false,
        },
      }),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
  return handler(request);
};

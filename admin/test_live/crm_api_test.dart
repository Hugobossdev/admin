import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/admin_api.dart';

void main() {
  test(
    'L08 actual Dart client reads global CRM and replays support management',
    () async {
      final env = Platform.environment;
      final api = AdminApiClient(baseUrl: env['L08_API_URL']!)
        ..accessToken = env['L08_ADMIN_ACCESS'];
      await api.fetchCurrentUser();
      await api.fetchCapabilities();
      // No selected kitchen: both CRM and a ticket already authorized by the server are global reads.
      final path = '/admin/customers/${env['L08_CUSTOMER_ID']}';
      final detail = await api.get(path, authenticated: true);
      expect(detail['piiAvailable'], true);
      expect(detail['orderingBlocked'], true);
      final notes = await api.get(
        '$path/resources?kind=notes&page=6&limit=20',
        authenticated: true,
      );
      expect(notes['items'], hasLength(6));
      final tp = '/admin/support/tickets/${env['L08_TICKET_ID']}';
      final ticket = (await api.get(tp, authenticated: true))['ticket'];
      final body = {
        'expectedVersion': ticket['version'],
        'assigneeId': ticket['assigneeId'],
        'priority': 'URGENT',
        'escalated': true,
        'reason': 'Synthetic Dart verification',
      };
      final key = api.newMutationKey();
      final first = await api.request(
        'PUT',
        '$tp/management',
        body: body,
        authenticated: true,
        idempotencyKey: key,
      );
      final second = await api.request(
        'PUT',
        '$tp/management',
        body: body,
        authenticated: true,
        idempotencyKey: key,
      );
      expect(first, second);
      expect(first['version'], ticket['version'] + 1);
      final history = await api.get(
        '$tp/history?page=6&limit=20',
        authenticated: true,
      );
      expect(history['items'], isNotEmpty);
    },
  );
}

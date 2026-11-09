import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/admin_api.dart';

void main() {
  test('Dart KDS uses persisted lines, version conflicts and durable QA/READY over real HTTP', () async {
    final api =
        AdminApiClient(
            baseUrl: Platform.environment['MIADOUNOU_ADMIN_LIVE_API']!,
          )
          ..accessToken = Platform.environment['MIADOUNOU_ADMIN_LIVE_ACCESS']
          ..refreshToken = Platform.environment['MIADOUNOU_ADMIN_LIVE_REFRESH'];
    final user = await api.fetchCurrentUser();
    await api.fetchCapabilities();
    api.kitchenScope.configure(
      await api.fetchAuthorizedKitchens(),
      role: user.role,
      staffKitchenId: user.kitchenId,
    );
    final id = Platform.environment['MIADOUNOU_KDS_TICKET']!;
    var ticket = await api.fetchKdsTicket(id);
    expect(ticket.lines.length, 2);
    expect(ticket.checked, false);
    await expectLater(
      api.completeKdsTicket(id, expectedVersion: ticket.version),
      throwsA(isA<AdminApiException>()),
    );
    for (final line in ticket.lines) {
      await api.updateKdsTicket(id, {
        'expectedVersion': ticket.version,
        'action': 'LINE',
        'lineIndex': line['index'],
        'state': 'DONE',
        'station': 'Poste Dart',
      });
      ticket = await api.fetchKdsTicket(id);
    }
    expect(ticket.linesComplete, true);
    expect(ticket.checked, false);
    await api.updateKdsTicket(id, {
      'expectedVersion': ticket.version,
      'action': 'CHECK',
      'quality': true,
      'packaging': true,
    });
    final oldVersion = ticket.version;
    ticket = await api.fetchKdsTicket(id);
    expect(ticket.checked, true);
    await expectLater(
      api.completeKdsTicket(id, expectedVersion: oldVersion),
      throwsA(isA<AdminApiException>()),
    );
    await api.completeKdsTicket(id, expectedVersion: ticket.version);
    expect((await api.fetchKdsTicket(id)).status, 'READY');
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/orders/cake_quotes_panel.dart';
import 'package:miadounou_admin/features/production/ticket_detail.dart';

AdminKdsTicket ticket(Map<String, dynamic> extra) => AdminKdsTicket.fromJson({
  'id': 't',
  'orderId': 'o',
  'status': 'PREPARING',
  'createdAt': '2026-11-16T21:26:00Z',
  ...extra,
});

void main() {
  final now = DateTime.parse('2026-11-18T05:31:00Z');

  test(
    'ticket bloqué : durée écoulée et retard sur l’estimation par défaut',
    () {
      final t = ticket({
        'expectedReadyAt': '2026-11-16T21:56:00Z',
        'readyAtEstimated': true,
      });
      final timing = kdsTiming(t, now)!;
      expect(timing.late, isTrue);
      expect(timing.text, startsWith('Depuis 32 h 05 · en retard de 31 h 35'));
      expect(timing.text, endsWith('(estimation)'));
    },
  );

  test('ticket à l’heure, puis plus de minuterie une fois prêt', () {
    final t = ticket({'expectedReadyAt': '2026-11-18T06:00:00Z'});
    expect(kdsTiming(t, now)!.late, isFalse);
    expect(kdsTiming(ticket({'status': 'READY'}), now), isNull);
  });

  test('échéance de devis : urgente sous 48 h ou dépassée', () {
    expect(cakeDeadline('2026-11-19T14:00:00Z', now), (
      text: 'dans 32 h',
      urgent: true,
    ));
    expect(cakeDeadline('2026-11-25T14:00:00Z', now).urgent, isFalse);
    expect(cakeDeadline('2026-11-17T14:00:00Z', now).text, 'échéance dépassée');
  });
}

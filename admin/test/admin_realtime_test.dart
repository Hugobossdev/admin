import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/core/admin_realtime.dart';
import 'package:miadounou_admin/core/live_sync.dart';
import 'package:miadounou_admin/core/realtime_wire.dart';

import 'support/report_fixture.dart';

const kitchen = '11111111-1111-4111-8111-111111111111';
const other = '22222222-2222-4222-8222-222222222222';

class Wire implements RealtimeWire {
  final controller = StreamController<String>(sync: true);
  final sent = <String>[];
  bool closed = false;
  @override
  Stream<String> get messages => controller.stream;
  @override
  void send(String packet) => sent.add(packet);
  void receive(String value) {
    if (!closed) controller.add(value);
  }

  void ready(String id) {
    receive('0{"pingInterval":25000,"pingTimeout":20000}');
    receive('40{"sid":"synthetic"}');
    receive(
      '431${jsonEncode([
        {'ok': true, 'kitchenId': id},
      ])}',
    );
  }

  void event(String id) => receive(
    '42${jsonEncode([
      'state.changed',
      {'eventId': id, 'type': 'order.updated', 'orderId': other, 'occurredAt': '2026-10-19T00:00:00Z'},
    ])}',
  );
  @override
  void close() {
    if (closed) return;
    closed = true;
    unawaited(controller.close());
  }
}

void main() {
  test('WebSocket endpoint never carries API credentials, query or token', () {
    final api = AdminApiClient(
      baseUrl: 'https://synthetic:password@core.test/api/v1?token=private',
    );
    expect(
      api.realtimeEndpoint.toString(),
      'wss://core.test/socket.io/?EIO=4&transport=websocket',
    );
  });
  testWidgets(
    'invalidation during an in-flight REST read queues one catch-up; forbidden profile never opens a socket',
    (tester) async {
      final pending = Completer<http.Response>();
      var reads = 0;
      final wires = <Wire>[];
      final api =
          AdminApiClient(
              baseUrl: 'https://core.test/api/v1',
              client: MockClient((r) async {
                if (r.url.path.endsWith('/dashboard')) {
                  reads++;
                  if (reads == 2) return pending.future;
                  return http.Response(
                    jsonEncode({'data': reportFixture(r.url)}),
                    200,
                    headers: {
                      'content-type': 'application/json; charset=utf-8',
                    },
                  );
                }
                return http.Response('{"data":{"count":0}}', 200);
              }),
            )
            ..accessToken = 'test'
            ..permissions = {'orders.read', 'dashboard.read'};
      api.kitchenScope.configure(const [
        AdminDashboardKitchen(id: kitchen, name: 'A'),
      ], role: 'ADMIN');
      final sync = AdminLiveSync(
        api,
        openRealtime: (_) {
          final w = Wire();
          wires.add(w);
          return w;
        },
      );
      await sync.refresh();
      wires.last.ready(kitchen);
      await tester.pump(const Duration(milliseconds: 150));
      expect(reads, 2);
      wires.last.event(kitchen);
      wires.last.event(other);
      await tester.pump(const Duration(milliseconds: 150));
      expect(reads, 2);
      pending.complete(
        http.Response(
          jsonEncode({
            'data': reportFixture(Uri.parse('https://core.test?range=today')),
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      );
      await tester.pumpAndSettle();
      expect(reads, 3);
      api.permissions = {'dashboard.read'};
      await sync.refresh();
      expect(wires.last.closed, true);
      expect(wires.length, 1);
      sync.dispose();
    },
  );
  testWidgets(
    'handshake auth, acknowledged kitchen and heartbeat precede invalidation',
    (tester) async {
      final wires = <Wire>[];
      var reads = 0;
      final rt = AdminRealtime(
        endpoint: Uri.parse(
          'wss://core.test/socket.io/?EIO=4&transport=websocket',
        ),
        onInvalidate: () => reads++,
        open: (uri) {
          expect(uri.toString(), isNot(contains('secret')));
          final w = Wire();
          wires.add(w);
          return w;
        },
      );
      rt.configure(token: 'secret', kitchenId: kitchen, enabled: true);
      expect(wires.single.sent, isEmpty);
      wires.single.ready(kitchen);
      expect(wires.single.sent.first, '40{"token":"secret"}');
      expect(wires.single.sent.last, contains('subscribe.kitchen'));
      expect(rt.connected, true);
      await tester.pump(const Duration(milliseconds: 150));
      expect(reads, 1);
      wires.single.receive('2');
      expect(wires.single.sent.last, '3');
      rt.dispose();
    },
  );
  testWidgets(
    'bursts and duplicate event IDs cause one REST invalidation; malformed events ignored',
    (tester) async {
      final wire = Wire();
      var reads = 0;
      final rt = AdminRealtime(
        endpoint: Uri.parse('ws://core.test'),
        onInvalidate: () => reads++,
        open: (_) => wire,
      );
      rt.configure(token: 'token', kitchenId: kitchen, enabled: true);
      wire.ready(kitchen);
      await tester.pump(const Duration(milliseconds: 150));
      wire.event(kitchen);
      wire.event(kitchen);
      wire.event(other);
      wire.receive('42["state.changed",{"eventId":"bad"}]');
      await tester.pump(const Duration(milliseconds: 150));
      expect(reads, 2);
      wire.event(kitchen);
      await tester.pump(const Duration(milliseconds: 150));
      expect(reads, 2);
      rt.dispose();
    },
  );
  testWidgets(
    'reconnect reauthenticates and rereads; old generation and pending batch are abandoned',
    (tester) async {
      final wires = <Wire>[];
      var reads = 0;
      final rt = AdminRealtime(
        endpoint: Uri.parse('ws://core.test'),
        onInvalidate: () => reads++,
        open: (_) {
          final w = Wire();
          wires.add(w);
          return w;
        },
      );
      rt.configure(token: 'first', kitchenId: kitchen, enabled: true);
      wires.last.ready(kitchen);
      await tester.pump(const Duration(milliseconds: 150));
      wires.last.receive('41');
      expect(rt.connected, false);
      await tester.pump(const Duration(seconds: 2));
      expect(wires.length, 2);
      wires.last.ready(kitchen);
      await tester.pump(const Duration(milliseconds: 150));
      expect(reads, 2);
      wires.last.event(kitchen);
      rt.configure(token: 'rotated', kitchenId: other, enabled: true);
      expect(wires[1].closed, true);
      await tester.pump(const Duration(milliseconds: 150));
      expect(reads, 2);
      wires.last.ready(other);
      expect(wires.last.sent.first, contains('rotated'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(reads, 3);
      rt.configure(token: null, kitchenId: null, enabled: false);
      await tester.pump(const Duration(minutes: 2));
      expect(wires.length, 3);
      rt.dispose();
    },
  );
  testWidgets(
    'missing handshake and rejected room reconnect with bounded backoff while REST remains possible',
    (tester) async {
      final wires = <Wire>[];
      final rt = AdminRealtime(
        endpoint: Uri.parse('ws://core.test'),
        onInvalidate: () {},
        open: (_) {
          final w = Wire();
          wires.add(w);
          return w;
        },
      );
      rt.configure(token: 't', kitchenId: kitchen, enabled: true);
      await tester.pump(const Duration(seconds: 10));
      expect(wires.first.closed, true);
      await tester.pump(const Duration(seconds: 2));
      expect(wires.length, 2);
      wires.last.receive('431[{"ok":false,"code":"FORBIDDEN"}]');
      expect(rt.connected, false);
      await tester.pump(const Duration(seconds: 4));
      expect(wires.length, 3);
      rt.dispose();
      await tester.pump(const Duration(minutes: 2));
      expect(wires.length, 3);
    },
  );
  testWidgets(
    'LiveSync socket invalidation, reconnect, token rotation and polling share REST single flight',
    (tester) async {
      var reads = 0;
      final wires = <Wire>[];
      final api =
          AdminApiClient(
              baseUrl: 'https://core.test/api/v1',
              client: MockClient((r) async {
                if (r.url.path.endsWith('/dashboard')) {
                  reads++;
                  return http.Response(
                    jsonEncode({'data': reportFixture(r.url)}),
                    200,
                    headers: {
                      'content-type': 'application/json; charset=utf-8',
                    },
                  );
                }
                return http.Response('{"data":{"count":0}}', 200);
              }),
            )
            ..accessToken = 'first'
            ..permissions = {'orders.read', 'dashboard.read'};
      api.kitchenScope.configure(const [
        AdminDashboardKitchen(id: kitchen, name: 'A'),
        AdminDashboardKitchen(id: other, name: 'B'),
      ], role: 'ADMIN');
      final sync = AdminLiveSync(
        api,
        interval: const Duration(seconds: 1),
        openRealtime: (_) {
          final w = Wire();
          wires.add(w);
          return w;
        },
      );
      await sync.refresh();
      expect(reads, 1);
      wires.last.ready(kitchen);
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pumpAndSettle();
      expect(reads, 2);
      wires.last.receive('41');
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(reads, 3); // Polling survives socket loss.
      api.accessToken = 'rotated';
      expect(wires.last.closed, false);
      expect(wires.length, 2);
      wires.last.ready(kitchen);
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pumpAndSettle();
      sync.setForeground(false);
      expect(wires.last.closed, true);
      final before = reads;
      await tester.pump(const Duration(seconds: 30));
      expect(reads, before);
      sync.setForeground(true);
      await tester.pumpAndSettle();
      expect(wires.length, 3);
      api.kitchenScope.select(null);
      await tester.pumpAndSettle();
      expect(wires.last.closed, true); // All kitchens is REST-only.
      await api.logout();
      await tester.pump(const Duration(minutes: 2));
      expect(sync.dashboard, isNull);
      sync.dispose();
    },
  );
}

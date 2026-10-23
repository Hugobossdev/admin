import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/core/live_sync.dart';
import 'package:miadounou_admin/core/realtime_wire.dart';

class IoWire implements RealtimeWire {
  IoWire(Uri uri) {
    unawaited(_connect(uri));
  }
  WebSocket? socket;
  final controller = StreamController<String>();
  bool closed = false;
  Future<void> _connect(Uri uri) async {
    try {
      final ws = await WebSocket.connect(uri.toString());
      socket = ws;
      if (closed) {
        await ws.close();
        return;
      }
      ws.listen(
        (value) {
          if (!closed && value is String) controller.add(value);
        },
        onDone: close,
        onError: (Object _) => close(),
      );
    } catch (_) {
      close();
    }
  }

  @override
  Stream<String> get messages => controller.stream;
  @override
  void send(String packet) => socket?.add(packet);
  @override
  void close() {
    if (closed) return;
    closed = true;
    unawaited(socket?.close());
    unawaited(controller.close());
  }
}

class Reads extends http.BaseClient {
  final inner = http.Client();
  int dashboards = 0;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    if (request.url.path.endsWith('/dashboard')) dashboards++;
    return inner.send(request);
  }

  @override
  void close() => inner.close();
}

Future<void> until(bool Function() check) async {
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  while (!check()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Real realtime/REST convergence timed out');
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  test('real Flutter coordinator authenticates kitchen, reconnects/rereads and polls during socket outage', () async {
    final base = Platform.environment['MIADOUNOU_ADMIN_LIVE_API'];
    if (base == null) fail('Run with the disposable --realtime harness');
    final url = Uri.parse(base);
    expect(['127.0.0.1', 'localhost'], contains(url.host));
    final reads = Reads();
    final api = AdminApiClient(baseUrl: base, client: reads)
      ..accessToken = Platform.environment['MIADOUNOU_ADMIN_LIVE_ACCESS']
      ..refreshToken = Platform.environment['MIADOUNOU_ADMIN_LIVE_REFRESH'];
    final wires = <IoWire>[];
    bool allow = true;
    AdminLiveSync? sync;
    try {
      await api.fetchCapabilities();
      final kitchens = await api.fetchAuthorizedKitchens();
      api.kitchenScope.configure(kitchens, role: 'ADMIN');
      sync = AdminLiveSync(
        api,
        interval: const Duration(milliseconds: 500),
        openRealtime: (uri) {
          if (!allow) return null;
          final w = IoWire(uri);
          wires.add(w);
          return w;
        },
      );
      await sync.refresh();
      await until(() => sync!.realtimeConnected);
      final before = reads.dashboards;
      await until(() => reads.dashboards > before);
      final connections = wires.length;
      wires.last.close();
      await until(() => wires.length > connections && sync!.realtimeConnected);
      final after = reads.dashboards;
      await until(() => reads.dashboards > after);
      allow = false;
      wires.last.close();
      await until(() => !sync!.realtimeConnected);
      final polling = reads.dashboards;
      await until(() => reads.dashboards > polling);
      sync.setForeground(false);
      final paused = reads.dashboards;
      await Future<void>.delayed(const Duration(milliseconds: 700));
      expect(reads.dashboards, paused);
      await api.logout();
      expect(sync.dashboard, isNull);
      expect(wires.every((w) => w.closed), true);
    } finally {
      sync?.dispose();
      reads.close();
      for (final w in wires) {
        w.close();
      }
    }
  }, timeout: const Timeout(Duration(minutes: 1)));
}

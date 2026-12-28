import 'package:flutter_test/flutter_test.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import 'package:miadounou_admin/core/kitchen_realtime.dart';
import 'package:miadounou_admin/core/admin_api.dart';

class TestSocket implements io.Socket {
  final handlers = <String, Function>{};
  bool closed = false;
  @override
  bool connected = false;
  Function? acknowledgement;
  dynamic subscription;
  String expectedEvent = 'subscribe.kitchen';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
  @override
  Function() on(String event, Function(dynamic) handler) {
    handlers[event] = handler;
    return () => handlers.remove(event);
  }

  @override
  io.Socket connect() {
    connected = true;
    handlers['connect']?.call(null);
    return this;
  }

  @override
  void emitWithAck(
    String event,
    dynamic data, {
    Function? ack,
    bool binary = false,
  }) {
    expect(event, expectedEvent);
    subscription = data;
    acknowledgement = ack;
  }

  @override
  void dispose() {
    closed = true;
    connected = false;
  }
}

void main() {
  test('Kitchen reconnects with fresh credentials and ignores stale sockets and other kitchens', () {
    final api = AdminApiClient(baseUrl: 'https://api.example.test/api/v1')
      ..accessToken = 'first'
      ..permissions = {'production.read'}
      ..kitchenScope.configure(const [
        AdminDashboardKitchen(id: 'kitchen-1', name: 'A'),
        AdminDashboardKitchen(id: 'kitchen-2', name: 'B'),
      ], role: 'ADMIN')
      ..kitchenScope.select('kitchen-1');
    final sockets = <TestSocket>[];
    var changes = 0;
    var live = false;
    final realtime = KitchenRealtime(
      api,
      onChanged: () => changes++,
      onConnection: (v) => live = v,
      socketFactory: (url, options) {
        expect(url, 'https://api.example.test');
        expect(options['auth'], {'token': api.accessToken});
        final socket = TestSocket();
        sockets.add(socket);
        return socket;
      },
    );
    realtime.sync();
    final first = sockets.single;
    expect(first.subscription, {'kitchenId': 'kitchen-1'});
    first.acknowledgement!({'ok': true});
    expect(live, isTrue);
    expect(changes, 1);
    first.handlers['kitchen.changed']!({'kitchenId': 'another'});
    expect(changes, 1);
    first.handlers['kitchen.changed']!({'kitchenId': 'kitchen-1'});
    expect(changes, 2);
    api.accessToken = 'rotated';
    realtime.sync();
    expect(first.closed, isTrue);
    expect(sockets.length, 2);
    first.handlers['kitchen.changed']!({'kitchenId': 'kitchen-1'});
    expect(changes, 2);
    realtime.pause(true);
    expect(sockets.last.closed, isTrue);
    expect(live, isFalse);
    realtime.pause(false);
    expect(sockets.length, 3);
    sockets.last.acknowledgement!({'ok': false});
    expect(live, isFalse);
    final old = sockets.last;
    api.kitchenScope.select('kitchen-2');
    expect(old.closed, isTrue);
    expect(sockets.last.subscription, {'kitchenId': 'kitchen-2'});
    api.permissions = {};
    realtime.sync();
    expect(sockets.last.closed, isTrue);
    realtime.dispose();
    sockets.last.handlers['kitchen.changed']!({'kitchenId': 'kitchen-1'});
    expect(changes, 2);
  });

  test('ADMIN in global scope follows every kitchen in the staff room, KDS does not', () {
    final api = AdminApiClient(baseUrl: 'https://api.example.test/api/v1')
      ..accessToken = 'token'
      ..permissions = {'orders.read', 'production.read'}
      ..kitchenScope.configure(const [
        AdminDashboardKitchen(id: 'kitchen-1', name: 'A'),
        AdminDashboardKitchen(id: 'kitchen-2', name: 'B'),
      ], role: 'ADMIN')
      ..kitchenScope.select(null);
    final sockets = <TestSocket>[];
    var changes = 0;
    final staff = KitchenRealtime(
      api,
      subscribeEvent: 'subscribe.staff',
      changeEvent: 'orders.changed',
      permission: 'orders.read',
      onChanged: () => changes++,
      onConnection: (_) {},
      socketFactory: (_, _) {
        final socket = TestSocket()..expectedEvent = 'subscribe.staff';
        sockets.add(socket);
        return socket;
      },
    )..sync();
    expect(sockets.single.subscription, {'kitchenId': 'all'});
    sockets.single.acknowledgement!({'ok': true});
    sockets.single.handlers['orders.changed']!({'kitchenId': 'kitchen-2'});
    expect(changes, 2);
    final kdsSockets = <TestSocket>[];
    final kds = KitchenRealtime(
      api,
      onChanged: () {},
      onConnection: (_) {},
      socketFactory: (_, _) {
        final socket = TestSocket();
        kdsSockets.add(socket);
        return socket;
      },
    )..sync();
    expect(kdsSockets, isEmpty);
    api.kitchenScope.select('kitchen-1');
    expect(sockets.last.subscription, {'kitchenId': 'kitchen-1'});
    expect(kdsSockets.single.subscription, {'kitchenId': 'kitchen-1'});
    staff.dispose();
    kds.dispose();
  });
}

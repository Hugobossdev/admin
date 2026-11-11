import 'package:socket_io_client/socket_io_client.dart' as io;

import 'admin_api.dart';

/// Invalidation only. REST remains the source of truth, including after reconnect.
/// Par défaut : salle cuisine (KDS). Avec `subscribe.staff` / `orders.changed` /
/// `orders.read` : salle équipe des commandes.
class KitchenRealtime {
  KitchenRealtime(
    this.api, {
    required this.onChanged,
    required this.onConnection,
    this.socketFactory = io.io,
    this.subscribeEvent = 'subscribe.kitchen',
    this.changeEvent = 'kitchen.changed',
    this.permission = 'production.read',
  }) {
    api.sessionVersion.addListener(sync);
    api.kitchenScope.addListener(sync);
  }
  final AdminApiClient api;
  final void Function() onChanged;
  final void Function(bool) onConnection;
  final io.Socket Function(String, Map<String, dynamic>) socketFactory;
  final String subscribeEvent;
  final String changeEvent;
  final String permission;
  io.Socket? _socket;
  String? _identity;
  bool _paused = false, _disposed = false;
  void sync() {
    if (_disposed || _paused) return;
    final scope = api.kitchenScope;
    // Salle équipe : un ADMIN au périmètre global suit toutes les cuisines ; le KDS reste par cuisine.
    final token = api.accessToken,
        kitchen =
            scope.selectedId ??
            (subscribeEvent == 'subscribe.staff' && scope.globalAllowed
                ? 'all'
                : null);
    if (token == null || kitchen == null || !api.allows(permission)) {
      _close();
      return;
    }
    final identity = '$token:$kitchen';
    if (_socket != null && identity == _identity) {
      if (!_socket!.connected) _socket!.connect();
      return;
    }
    _close();
    _identity = identity;
    final socket = socketFactory(
      api.realtimeOrigin,
      io.OptionBuilder()
          .setTransports(['websocket'])
          .disableAutoConnect()
          .enableForceNew()
          .setAuth({'token': token})
          .build(),
    );
    _socket = socket;
    bool current() => !_disposed && !_paused && identical(socket, _socket);
    socket.onConnect((_) {
      if (!current()) return;
      socket.emitWithAck(
        subscribeEvent,
        {'kitchenId': kitchen},
        ack: (value) {
          if (!current()) return;
          final ok = value is Map && value['ok'] == true;
          onConnection(ok);
          if (ok) onChanged();
        },
      );
    });
    socket.on(changeEvent, (value) {
      if (current() &&
          value is Map &&
          (kitchen == 'all' || value['kitchenId'] == kitchen)) {
        onChanged();
      }
    });
    socket.onDisconnect((_) {
      if (current()) onConnection(false);
    });
    socket.onConnectError((_) {
      if (current()) onConnection(false);
    });
    socket.connect();
  }

  void pause(bool value) {
    _paused = value;
    if (value) {
      _close();
    } else {
      sync();
    }
  }

  void _close() {
    final old = _socket;
    _socket = null;
    _identity = null;
    old?.dispose();
    if (!_disposed) onConnection(false);
  }

  void dispose() {
    _disposed = true;
    api.sessionVersion.removeListener(sync);
    api.kitchenScope.removeListener(sync);
    _close();
  }
}

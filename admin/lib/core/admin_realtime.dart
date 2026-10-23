import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'realtime_wire.dart';
import 'realtime_wire_stub.dart'
    if (dart.library.js_interop) 'realtime_wire_web.dart';

/// Engine.IO v4 / Socket.IO default namespace, WebSocket only.
/// No event payload is used as a business snapshot.
class AdminRealtime extends ChangeNotifier {
  AdminRealtime({
    required this.endpoint,
    required this.onInvalidate,
    RealtimeWire? Function(Uri)? open,
  }) : _open = open ?? openRealtimeWire;
  final Uri endpoint;
  final void Function() onInvalidate;
  final RealtimeWire? Function(Uri) _open;
  RealtimeWire? _wire;
  StreamSubscription<String>? _subscription;
  Timer? _retry, _deadline, _batch;
  final _seen = <String>{};
  String? _token, _kitchen;
  bool _disposed = false, connected = false, _acknowledged = false;
  int _generation = 0, _failures = 0;
  Duration _heartbeat = const Duration(seconds: 45);
  static final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    caseSensitive: false,
  );

  void configure({
    required String? token,
    required String? kitchenId,
    required bool enabled,
  }) {
    final nextToken = enabled ? token : null;
    final nextKitchen = enabled ? kitchenId : null;
    if (_disposed || (_token == nextToken && _kitchen == nextKitchen)) return;
    _stop();
    _token = nextToken;
    _kitchen = nextKitchen;
    _failures = 0;
    _seen.clear();
    if (_token != null && _kitchen != null && _uuid.hasMatch(_kitchen!)) {
      _connect();
    }
    notifyListeners();
  }

  void _connect() {
    if (_disposed || _token == null || _kitchen == null) return;
    final generation = ++_generation;
    try {
      final wire = _open(endpoint);
      if (wire == null) {
        return; // Unsupported platform: REST polling remains active.
      }
      _wire = wire;
      _subscription = wire.messages.listen(
        (packet) {
          if (generation != _generation || _disposed) return;
          try {
            _packet(packet);
          } catch (_) {
            _lost();
          }
        },
        onDone: () {
          if (generation == _generation && !_disposed) _lost();
        },
        onError: (Object _) {
          if (generation == _generation && !_disposed) _lost();
        },
      );
      _arm(const Duration(seconds: 10));
    } catch (_) {
      _lost();
    }
  }

  void _arm(Duration duration) {
    _deadline?.cancel();
    _deadline = Timer(duration, _lost);
  }

  void _packet(String packet) {
    if (packet.length > 8192) {
      _lost();
      return;
    }
    if (packet.startsWith('0')) {
      final hello = jsonDecode(packet.substring(1));
      if (hello is! Map ||
          hello['pingInterval'] is! int ||
          hello['pingTimeout'] is! int) {
        _lost();
        return;
      }
      final ms = (hello['pingInterval'] as int) + (hello['pingTimeout'] as int);
      if (ms < 1000 || ms > 120000) {
        _lost();
        return;
      }
      _heartbeat = Duration(milliseconds: ms);
      _wire?.send('40${jsonEncode({'token': _token})}');
    } else if (packet == '2') {
      _wire?.send('3');
      if (connected) _arm(_heartbeat);
    } else if (packet.startsWith('40')) {
      _wire?.send(
        '421${jsonEncode([
          'subscribe.kitchen',
          {'kitchenId': _kitchen},
        ])}',
      );
    } else if (packet.startsWith('431')) {
      final ack = jsonDecode(packet.substring(3));
      if (ack is! List ||
          ack.length != 1 ||
          ack[0] is! Map ||
          ack[0]['ok'] != true ||
          ack[0]['kitchenId'] != _kitchen) {
        _lost();
        return;
      }
      _acknowledged = true;
      connected = true;
      _failures = 0;
      _arm(_heartbeat);
      notifyListeners();
      _invalidate(); // Re-read after every subscription, including reconnect.
    } else if (packet.startsWith('42') && _acknowledged) {
      final event = jsonDecode(packet.substring(2));
      if (event is! List ||
          event.length != 2 ||
          event[0] != 'state.changed' ||
          event[1] is! Map) {
        return;
      }
      final value = event[1] as Map;
      final id = value['eventId'],
          order = value['orderId'],
          type = value['type'],
          at = value['occurredAt'];
      if (id is! String ||
          !_uuid.hasMatch(id) ||
          (order != null && (order is! String || !_uuid.hasMatch(order))) ||
          type is! String ||
          type.isEmpty ||
          type.length > 120 ||
          at is! String ||
          DateTime.tryParse(at) == null ||
          !_seen.add(id)) {
        return;
      }
      if (_seen.length > 512) _seen.remove(_seen.first);
      _invalidate();
    } else if (packet == '1' ||
        packet.startsWith('41') ||
        packet.startsWith('44')) {
      _lost();
    }
  }

  void _invalidate() {
    if (_batch != null) return;
    _batch = Timer(const Duration(milliseconds: 150), () {
      _batch = null;
      if (!_disposed && connected) onInvalidate();
    });
  }

  void _stop() {
    _generation++;
    _retry?.cancel();
    _deadline?.cancel();
    _batch?.cancel();
    _batch = null;
    unawaited(_subscription?.cancel());
    _subscription = null;
    _wire?.close();
    _wire = null;
    connected = false;
    _acknowledged = false;
  }

  void _lost() {
    _stop();
    if (_disposed || _token == null || _kitchen == null) return;
    final seconds = math.min(30, 2 * (1 << math.min(_failures++, 4)));
    _retry = Timer(Duration(seconds: seconds), _connect);
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stop();
    _token = null;
    _kitchen = null;
    _seen.clear();
    super.dispose();
  }
}

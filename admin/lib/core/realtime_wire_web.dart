import 'dart:async';
import 'dart:js_interop';

import 'realtime_wire.dart';

@JS('WebSocket')
extension type _Socket._(JSObject _) implements JSObject {
  external factory _Socket(JSString url);
  external void send(JSString data);
  external void close();
  external void addEventListener(JSString name, JSFunction listener);
  external void removeEventListener(JSString name, JSFunction listener);
}

extension type _Message(JSObject _) implements JSObject {
  external JSAny? get data;
}

RealtimeWire? openRealtimeWire(Uri uri) => _WebWire(uri);

class _WebWire implements RealtimeWire {
  _WebWire(Uri uri) : socket = _Socket(uri.toString().toJS) {
    message = ((_Message event) {
      final data = event.data;
      if (!closed && data != null && data.isA<JSString>()) {
        controller.add((data as JSString).toDart);
      }
    }).toJS;
    done = ((JSAny? _) => close()).toJS;
    socket.addEventListener('message'.toJS, message);
    socket.addEventListener('close'.toJS, done);
    socket.addEventListener('error'.toJS, done);
  }
  final _Socket socket;
  final controller = StreamController<String>();
  late final JSFunction message, done;
  bool closed = false;
  @override
  Stream<String> get messages => controller.stream;
  @override
  void send(String packet) {
    if (!closed) socket.send(packet.toJS);
  }

  @override
  void close() {
    if (closed) return;
    closed = true;
    socket.removeEventListener('message'.toJS, message);
    socket.removeEventListener('close'.toJS, done);
    socket.removeEventListener('error'.toJS, done);
    socket.close();
    unawaited(controller.close());
  }
}

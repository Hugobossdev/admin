import 'dart:js_interop';

@JS('AudioContext')
extension type _AudioContext._(JSObject _) implements JSObject {
  external factory _AudioContext();
  external double get currentTime;
  external JSObject get destination;
  external JSPromise<JSAny?> resume();
  external _Oscillator createOscillator();
}

extension type _Oscillator._(JSObject _) implements JSObject {
  external _Param get frequency;
  external void connect(JSObject target);
  external void start(double at);
  external void stop(double at);
}

extension type _Param._(JSObject _) implements JSObject {
  external set value(double value);
}

_AudioContext? _context;

/// Deux notes brèves. Le navigateur n'autorise le son qu'après un clic :
/// ouvrir le mode cuisine en est un.
void playKitchenAlert() {
  try {
    final context = _context ??= _AudioContext();
    context.resume();
    for (final (delay, pitch) in const [(0.0, 880.0), (0.25, 1175.0)]) {
      final at = context.currentTime + delay;
      context.createOscillator()
        ..frequency.value = pitch
        ..connect(context.destination)
        ..start(at)
        ..stop(at + 0.2);
    }
  } catch (_) {
    // Pas de sortie audio : le ticket reste affiché.
  }
}

import 'dart:async';
import 'dart:js_interop';

extension type _Frame._(JSObject _) implements JSObject {
  external set srcdoc(JSString value);
  external _Style get style;
  external _Window? get contentWindow;
  external set onload(JSFunction? value);
  external void remove();
}

extension type _Style._(JSObject _) implements JSObject {
  external set cssText(JSString value);
}

extension type _Window._(JSObject _) implements JSObject {
  external void focus();
  external void print();
}

extension type _Body._(JSObject _) implements JSObject {
  external void append(JSObject node);
}

@JS('document.createElement')
external _Frame _createElement(JSString tag);
@JS('document.body')
external _Body get _body;

/// Imprime un document HTML via un cadre invisible (pas de fenêtre surgissante,
/// aucun script injecté dans le document imprimé).
bool printHtml(String html) {
  final frame = _createElement('iframe'.toJS)
    ..style.cssText =
        'position:fixed;right:0;bottom:0;width:0;height:0;border:0'.toJS;
  frame.onload = (() {
    final window = frame.contentWindow;
    window?.focus();
    window?.print();
    Timer(const Duration(seconds: 60), () => frame.remove());
  }).toJS;
  frame.srcdoc = html.toJS;
  _body.append(frame);
  return true;
}

import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

@JS('Blob')
extension type _Blob._(JSObject _) implements JSObject {
  external factory _Blob(JSArray<JSAny> parts, JSObject options);
}

extension type _Link._(JSObject _) implements JSObject {
  external set href(JSString value);
  external set download(JSString value);
  external void click();
}

@JS('document.createElement')
external _Link _element(JSString tag);
@JS('URL.createObjectURL')
external JSString _url(_Blob blob);
@JS('URL.revokeObjectURL')
external void _revoke(JSString url);
void downloadReport(String filename, String mimeType, Uint8List bytes) {
  final url = _url(
    _Blob(<JSAny>[bytes.toJS].toJS, {'type': mimeType}.jsify()! as JSObject),
  );
  final link = _element('a'.toJS)
    ..href = url
    ..download = filename.toJS;
  link.click();
  Timer(const Duration(seconds: 2), () => _revoke(url));
}

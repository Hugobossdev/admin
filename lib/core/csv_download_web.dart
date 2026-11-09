import 'dart:async';
import 'dart:js_interop';

@JS('Blob')
extension type _CsvBlob._(JSObject _) implements JSObject {
  external factory _CsvBlob(JSArray<JSAny> parts, JSObject options);
}

extension type _DownloadLink._(JSObject _) implements JSObject {
  external set href(JSString value);
  external set download(JSString value);
  external void click();
}

@JS('document.createElement')
external _DownloadLink _createElement(JSString tag);
@JS('URL.createObjectURL')
external JSString _createObjectUrl(_CsvBlob blob);
@JS('URL.revokeObjectURL')
external void _revokeObjectUrl(JSString url);

void downloadCsv(String filename, String csv) {
  final blob = _CsvBlob(
    <JSAny>[csv.toJS].toJS,
    {'type': 'text/csv;charset=utf-8'}.jsify()! as JSObject,
  );
  final url = _createObjectUrl(blob);
  final link = _createElement('a'.toJS)
    ..href = url
    ..download = filename.toJS;
  link.click();
  Timer(const Duration(seconds: 1), () => _revokeObjectUrl(url));
}

import 'dart:js_interop';

@JS('window.open')
external JSAny? _open(JSString url, JSString target, JSString features);
// Invoked synchronously by the user's click, with no referrer or opener access.
void openPrivateDownload(String url) {
  _open(url.toJS, '_blank'.toJS, 'noopener,noreferrer'.toJS);
}

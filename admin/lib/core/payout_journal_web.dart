import 'dart:js_interop';

@JS('window.localStorage')
external _Storage get _storage;

extension type _Storage(JSObject _) implements JSObject {
  external JSString? getItem(JSString key);
  external void setItem(JSString key, JSString value);
}

String _key(String namespace) => 'miadounou.payout-recovery.v1:$namespace';
String? readPayoutJournal(String namespace) =>
    _storage.getItem(_key(namespace).toJS)?.toDart;
void writePayoutJournal(String namespace, String value) =>
    _storage.setItem(_key(namespace).toJS, value.toJS);

import 'dart:js_interop';

import 'proof_file.dart';
import 'proof_selection.dart';

@JS('document.createElement')
external _Input _create(JSString tag);

@JS('document.body')
external _Body get _body;
@JS('window.addEventListener')
external void _listen(JSString name, JSFunction callback);
@JS('window.removeEventListener')
external void _unlisten(JSString name, JSFunction callback);

extension type _Body(JSObject _) implements JSObject {
  external void appendChild(_Input input);
}

extension type _Input(JSObject _) implements JSObject {
  external set type(JSString value);
  external set accept(JSString value);
  external _Files? get files;
  external void addEventListener(JSString name, JSFunction callback);
  external void removeEventListener(JSString name, JSFunction callback);
  external void setAttribute(JSString name, JSString value);
  external void remove();
  external void click();
}

extension type _Files(JSObject _) implements JSObject {
  external int get length;
  external _File? item(int index);
}

extension type _File(JSObject _) implements JSObject {
  external JSString get name;
  external JSString get type;
  external int get size;
  external JSPromise<JSArrayBuffer> arrayBuffer();
}

Future<ProofFile?> pickProof() {
  final input = _create('input'.toJS)
    ..type = 'file'.toJS
    ..accept = 'image/png,image/jpeg,application/pdf'.toJS;
  late final JSFunction onCancel, onChange, onFocus;
  final selection = ProofSelection<ProofFile>(
    cleanup: () {
      input.removeEventListener('cancel'.toJS, onCancel);
      input.removeEventListener('change'.toJS, onChange);
      _unlisten('focus'.toJS, onFocus);
      input.remove();
    },
    read: () async {
      final files = input.files;
      final file = files != null && files.length == 1 ? files.item(0) : null;
      if (file == null) {
        return null;
      }
      if (file.size < 1 || file.size > 5 * 1024 * 1024) {
        throw const FormatException(
          'Le justificatif doit peser de 1 octet à 5 Mio.',
        );
      }
      final buffer = await file.arrayBuffer().toDart;
      final result = ProofFile(
        file.name.toDart,
        file.type.toDart,
        buffer.toDart.asUint8List(),
      )..validate();
      return result;
    },
  );
  onCancel = ((JSAny? _) => selection.cancel()).toJS;
  onChange = ((JSAny? _) {
    selection.changed();
  }).toJS;
  onFocus = ((JSAny? _) => selection.returnedFocus()).toJS;
  input.addEventListener('cancel'.toJS, onCancel);
  input.addEventListener('change'.toJS, onChange);
  _listen('focus'.toJS, onFocus);
  input.setAttribute(
    'style'.toJS,
    'position:fixed;left:-10000px;top:0;width:1px;height:1px'.toJS,
  );
  input.setAttribute('aria-hidden'.toJS, 'true'.toJS);
  try {
    _body.appendChild(input);
    input.click(); // Directly within the user's click, before any await.
  } catch (error, stack) {
    selection.fail(error, stack);
  }
  return selection.future;
}

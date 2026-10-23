import 'dart:async';

/// Settles a native picker once, including missing change/cancel events.
class ProofSelection<T> {
  ProofSelection({
    required this.read,
    required this.cleanup,
    Duration deadline = const Duration(minutes: 2),
  }) {
    _deadline = Timer(deadline, () {
      if (_result.isCompleted) return;
      _finish();
      _result.completeError(
        const FormatException(
          'La sélection du justificatif a expiré. Sélectionne à nouveau le fichier.',
        ),
      );
    });
  }

  final Future<T?> Function() read;
  final void Function() cleanup;
  final _result = Completer<T?>();
  late final Timer _deadline;
  Timer? _focus;
  bool _reading = false;
  Future<T?> get future => _result.future;

  void returnedFocus() {
    if (_result.isCompleted || _reading) return;
    _focus?.cancel();
    // A native change event may arrive just after focus is restored.
    _focus = Timer(const Duration(seconds: 1), changed);
  }

  void cancel() {
    if (_result.isCompleted || _reading) return;
    _finish();
    _result.complete(null);
  }

  void fail(Object error, StackTrace stack) {
    if (_result.isCompleted) return;
    _finish();
    _result.completeError(error, stack);
  }

  Future<void> changed() async {
    if (_result.isCompleted || _reading) return;
    _reading = true;
    _focus?.cancel();
    try {
      final value = await read();
      if (_result.isCompleted) return;
      _finish();
      _result.complete(value);
    } catch (error, stack) {
      fail(error, stack);
    }
  }

  void _finish() {
    _deadline.cancel();
    _focus?.cancel();
    cleanup();
  }
}

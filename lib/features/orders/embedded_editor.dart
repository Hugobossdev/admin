import 'package:flutter/widgets.dart';

/// Signale à la fiche hôte quand un éditeur intégré diverge de la version
/// chargée. La signature est comparée à chaque `build` : aucune saisie n'a donc
/// besoin d'être branchée une par une.
mixin DirtyReporter<T extends StatefulWidget> on State<T> {
  ValueChanged<bool>? get onDirtyChanged;

  /// État éditable sérialisé ; deux signatures égales = aucune modification.
  String get dirtySignature;

  String? _baseline;
  bool _reported = false;

  /// À appeler au début de `build`.
  void trackDirty() {
    _baseline ??= dirtySignature;
    final dirty = dirtySignature != _baseline;
    if (dirty == _reported) return;
    _reported = dirty;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) onDirtyChanged?.call(dirty);
    });
  }

  /// La version enregistrée devient la référence (après un enregistrement).
  void markClean() => _baseline = dirtySignature;
}

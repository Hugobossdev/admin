import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../ui/admin_tokens.dart';

String kitchenError(Object e) => e is AdminApiException
    ? e.message
    : 'Chargement impossible. Vérifie le réseau puis réessaie.';
Map<String, dynamic> kitchenObject(dynamic value) {
  if (value is! Map<String, dynamic>) {
    throw const FormatException('Réponse cuisine invalide');
  }
  return value;
}

List<Map<String, dynamic>> kitchenRows(dynamic value) {
  if (value is! List) throw const FormatException('Liste cuisine invalide');
  return value.map(kitchenObject).toList();
}

Widget kitchenErrorText(String? error) => error == null
    ? const SizedBox.shrink()
    : Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Semantics(
          liveRegion: true,
          child: Text(
            error,
            style: const TextStyle(color: AdminColors.errorText),
          ),
        ),
      );
Widget kitchenGrid(List<Widget> children) => LayoutBuilder(
  builder: (context, c) => Wrap(
    spacing: 16,
    runSpacing: 16,
    children: children
        .map(
          (w) => SizedBox(
            width: c.maxWidth < 620 ? c.maxWidth : (c.maxWidth - 16) / 2,
            child: w,
          ),
        )
        .toList(),
  ),
);
Widget kitchenPagination(
  int page,
  bool hasMore,
  bool busy,
  ValueChanged<int> change,
) => Wrap(
  spacing: 12,
  crossAxisAlignment: WrapCrossAlignment.center,
  children: [
    TextButton(
      onPressed: busy || page == 1 ? null : () => change(page - 1),
      child: const Text('Précédent'),
    ),
    Text('Page $page'),
    TextButton(
      onPressed: busy || !hasMore ? null : () => change(page + 1),
      child: const Text('Suivant'),
    ),
  ],
);
String? kitchenRequired(String? value) =>
    value == null || value.trim().isEmpty ? 'Champ obligatoire' : null;
String? kitchenInteger(String? value, int min, int max) {
  final n = int.tryParse(value?.trim() ?? '');
  return n == null || n < min || n > max ? 'Entier entre $min et $max' : null;
}

// Validate all fields, then reveal the first invalid one after errors are laid out.
bool validateKitchenForm(FormState form) {
  final invalid = form.validateGranularly();
  if (invalid.isEmpty) return true;
  final first = invalid.first;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (first.mounted) {
      Scrollable.ensureVisible(
        first.context,
        alignment: 0.2,
        duration: const Duration(milliseconds: 180),
      );
    }
  });
  return false;
}

Widget kitchenDialogActions(String? error, List<Widget> actions) => SizedBox(
  width: double.infinity,
  child: Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (error != null) kitchenErrorText(error),
      Wrap(
        alignment: WrapAlignment.end,
        spacing: 8,
        runSpacing: 8,
        children: actions,
      ),
    ],
  ),
);

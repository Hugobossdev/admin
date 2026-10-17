import 'package:flutter/material.dart';

import '../../core/list_query.dart';

class AdminPaginationBar extends StatelessWidget {
  const AdminPaginationBar({
    required this.query,
    required this.shown,
    required this.loading,
    required this.onPage,
    this.error,
    super.key,
  });
  final AdminListQuery query;
  final int shown;
  final bool loading;
  final ValueChanged<int> onPage;
  final String? error;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Wrap(
      spacing: 12,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          error != null
              ? 'Résultats non actualisés : réessaie le chargement.'
              : loading
              ? 'Chargement…'
              : '$shown affiché(s) sur ${query.total} résultats · page ${query.page}/${query.lastPage}',
        ),
        if (!loading && error == null && query.total == 0)
          Text(
            query.search.isEmpty && query.filter.isEmpty
                ? 'La liste est vide dans ce périmètre.'
                : 'Aucun résultat pour ces filtres.',
          ),
        OutlinedButton.icon(
          onPressed: loading || error != null || !query.hasPrevious
              ? null
              : () => onPage(query.page - 1),
          icon: const Icon(Icons.chevron_left),
          label: const Text('Précédent'),
        ),
        OutlinedButton.icon(
          onPressed: loading || error != null || !query.hasNext
              ? null
              : () => onPage(query.page + 1),
          icon: const Icon(Icons.chevron_right),
          label: const Text('Suivant'),
        ),
      ],
    ),
  );
}

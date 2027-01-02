import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../kitchens/kitchen_widgets.dart';
import '../orders/management/order_vocabulary.dart';
import 'crm_write_form.dart';

import 'package:miadounou_admin/features/shell/operation_records.dart';

const reviewLabels = {
  'PENDING': 'À modérer',
  'PUBLISHED': 'Publié',
  'REJECTED': 'Refusé',
  'HIDDEN': 'Masqué',
};

const _targets = {
  null: 'Tous les avis',
  'DISH': 'Plats',
  'ORDER': 'Commandes entières',
};

/// Motif envoyé quand il n'y a rien à relire.
const _ratingOnly = 'Note sans commentaire';

class ReviewsPanel extends StatefulWidget {
  const ReviewsPanel({super.key, required this.api});
  final AdminApiClient api;
  @override
  State<ReviewsPanel> createState() => _ReviewsPanelState();
}

class _ReviewsPanelState extends State<ReviewsPanel> {
  List<Map<String, dynamic>> rows = [];
  String status = 'PENDING';
  String? cursor, error, target;
  bool busy = false;
  int generation = 0;
  @override
  void initState() {
    super.initState();
    widget.api.sessionVersion.addListener(changed);
    widget.api.kitchenScope.addListener(changed);
    load();
  }

  void changed() {
    load();
  }

  @override
  void dispose() {
    generation++;
    widget.api.sessionVersion.removeListener(changed);
    widget.api.kitchenScope.removeListener(changed);
    super.dispose();
  }

  Future<void> load({bool more = false}) async {
    final g = ++generation;
    setState(() {
      busy = true;
      error = null;
      if (!more) {
        rows = [];
        cursor = null;
      }
    });
    if (!widget.api.allows('support.read')) {
      setState(() {
        busy = false;
        error = 'Accès aux avis non autorisé.';
      });
      return;
    }
    try {
      final q = Uri(
        queryParameters: {
          'status': status,
          'limit': '20',
          if (target != null) 'target': target!,
          if (more && cursor != null) 'cursor': cursor!,
          if (widget.api.kitchenScope.selectedId != null)
            'kitchenId': widget.api.kitchenScope.selectedId!,
        },
      ).query;
      final d = kitchenObject(
        await widget.api.get('/admin/reviews?$q', authenticated: true),
      );
      if (mounted && g == generation) {
        setState(() {
          rows = [...rows, ...kitchenRows(d['items'])];
          cursor = d['nextCursor'] as String?;
        });
      }
    } catch (e) {
      if (mounted && g == generation) setState(() => error = kitchenError(e));
    } finally {
      if (mounted && g == generation) setState(() => busy = false);
    }
  }

  Future<void> moderate(Map<String, dynamic> row, String decision) async {
    final g = generation;
    final pending = widget.api.pendingCatalogWrite(
      '/admin/reviews/${row['id']}/moderation',
    );
    if (decision == 'PUBLISHED' &&
        '${row['comment']}'.isEmpty &&
        (pending == null || pending.body['reason'] == _ratingOnly)) {
      return _publishRating(row, resume: pending != null);
    }
    final status = pending?.body['status'] as String? ?? decision;
    await showDialog<bool>(
      context: context,
      builder: (_) => CrmWriteForm(
        api: widget.api,
        kind: 'review',
        path: '/admin/reviews/${row['id']}/moderation',
        initial: {
          'version': row['version'],
          'status': status,
          'comment': row['comment'],
        },
        title:
            '${{'PUBLISHED': 'Publier', 'REJECTED': 'Refuser', 'HIDDEN': 'Masquer'}[status]} l’avis · ${row['rating']}/5',
        permission: 'support.write',
      ),
    );
    if (mounted && g == generation) await load();
  }

  /// Une note seule n'a rien à relire : un geste suffit, le serveur garde le motif.
  Future<void> _publishRating(
    Map<String, dynamic> row, {
    required bool resume,
  }) async {
    final g = generation;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.api.saveRecoverable(
        'POST',
        '/admin/reviews/${row['id']}/moderation',
        {
          'version': row['version'],
          'status': 'PUBLISHED',
          'reason': _ratingOnly,
        },
        resume: resume,
      );
      if (mounted && g == generation) await load();
    } catch (e) {
      if (mounted && g == generation) {
        setState(() {
          busy = false;
          error = kitchenError(e);
        });
      }
    }
  }

  Future<void> history(Map<String, dynamic> row) async {
    final g = generation;
    try {
      final history = kitchenRows(
        await widget.api.get(
          '/admin/reviews/${row['id']}/history',
          authenticated: true,
        ),
      );
      if (!mounted || g != generation) return;
      await showDialog<void>(
        context: context,
        builder: (_) => _ReviewHistory(api: widget.api, entries: history),
      );
    } catch (e) {
      if (mounted && g == generation) setState(() => error = kitchenError(e));
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      Text('Avis clients', style: Theme.of(context).textTheme.headlineSmall),
      const Text(
        'Les avis soumis restent privés jusqu’à leur publication. Chaque décision exige un motif et est conservée dans l’historique ; une note sans commentaire se publie en un geste.',
      ),
      const SizedBox(height: 16),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: reviewLabels.entries
            .map(
              (e) => ChoiceChip(
                label: Text(e.value),
                selected: status == e.key,
                onSelected: busy
                    ? null
                    : (_) {
                        setState(() => status = e.key);
                        load();
                      },
              ),
            )
            .toList(),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final e in _targets.entries)
            ChoiceChip(
              label: Text(e.value),
              selected: target == e.key,
              onSelected: busy
                  ? null
                  : (_) {
                      setState(() => target = e.key);
                      load();
                    },
            ),
        ],
      ),
      if (busy) const LinearProgressIndicator(),
      kitchenErrorText(error),
      TextButton(
        onPressed: busy ? null : () => load(),
        child: const Text('Actualiser'),
      ),
      if (!busy && error == null && rows.isEmpty)
        const Padding(
          padding: EdgeInsets.all(24),
          child: Text('Aucun avis dans cette file.'),
        ),
      for (final row in rows)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${row['rating']}/5 · ${reviewLabels[row['status']]}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(
                  '${row['productName'] ?? 'Commande entière'}',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                '${row['comment']}'.isEmpty
                    ? const Text('Sans commentaire')
                    : SelectableText('${row['comment']}'),
                Text('Commande ${shortenIds('${row['orderId']}')}'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    TextButton(
                      onPressed: () => history(row),
                      child: const Text('Historique'),
                    ),
                    if (widget.api.allows('support.write')) ...[
                      if (['PENDING', 'HIDDEN'].contains(row['status']))
                        FilledButton(
                          onPressed: busy
                              ? null
                              : () => moderate(row, 'PUBLISHED'),
                          child: const Text('Publier'),
                        ),
                      if (row['status'] == 'PENDING')
                        OutlinedButton(
                          onPressed: busy
                              ? null
                              : () => moderate(row, 'REJECTED'),
                          child: const Text('Refuser'),
                        ),
                      if (row['status'] == 'PUBLISHED')
                        OutlinedButton(
                          onPressed: busy
                              ? null
                              : () => moderate(row, 'HIDDEN'),
                          child: const Text('Masquer'),
                        ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      if (cursor != null)
        TextButton(
          onPressed: busy ? null : () => load(more: true),
          child: const Text('Charger plus d’avis'),
        ),
    ],
  );
}

class _ReviewHistory extends StatefulWidget {
  const _ReviewHistory({required this.api, required this.entries});
  final AdminApiClient api;
  final List<Map<String, dynamic>> entries;
  @override
  State<_ReviewHistory> createState() => _ReviewHistoryState();
}

class _ReviewHistoryState extends State<_ReviewHistory> {
  bool valid = true;
  @override
  void initState() {
    super.initState();
    widget.api.sessionVersion.addListener(changed);
    widget.api.kitchenScope.addListener(changed);
  }

  void changed() {
    if (mounted) setState(() => valid = false);
  }

  @override
  void dispose() {
    widget.api.sessionVersion.removeListener(changed);
    widget.api.kitchenScope.removeListener(changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Historique de modération'),
    content: SizedBox(
      width: 600,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: valid
              ? widget.entries
                    .map(
                      (e) => Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Text(
                          '${formatDateTime(DateTime.tryParse('${e['createdAt']}'))} · ${e['action']}\n${e['reason']}',
                        ),
                      ),
                    )
                    .toList()
              : [const Text('Le contexte a changé. Relis le dossier.')],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Fermer'),
      ),
    ],
  );
}

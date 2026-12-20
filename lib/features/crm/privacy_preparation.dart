import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../kitchens/kitchen_widgets.dart';
import '../shell/operation_actions.dart';
import '../shell/operation_form.dart';
import 'customer_detail.dart' show crmDate;

/// État réel de la suppression d'un compte : anonymisé, planifié par le worker ou aucun (demande antérieure).
String accountDeletionLabel(Map state) {
  if (state['anonymizedAt'] != null) {
    return 'Compte anonymisé le ${crmDate(state['anonymizedAt'])}. Commandes, paiements et écritures conservés.';
  }
  if (state['deletionScheduledAt'] != null) {
    return 'Anonymisation automatique prévue le ${crmDate(state['deletionScheduledAt'])}.';
  }
  return 'Aucune anonymisation planifiée pour ce compte.';
}

class PrivacyPreparationDialog extends StatefulWidget {
  const PrivacyPreparationDialog({
    super.key,
    required this.api,
    required this.ticketId,
  });
  final AdminApiClient api;
  final String ticketId;
  @override
  State<PrivacyPreparationDialog> createState() =>
      _PrivacyPreparationDialogState();
}

class _PrivacyPreparationDialogState extends State<PrivacyPreparationDialog> {
  Map<String, dynamic>? data;
  String? error;
  bool busy = true, stale = false;
  int generation = 0;
  String get path =>
      '/admin/support/tickets/${widget.ticketId}/privacy-preparation';
  @override
  void initState() {
    super.initState();
    widget.api.sessionVersion.addListener(changed);
    widget.api.kitchenScope.addListener(changed);
    load();
  }

  void changed() {
    generation++;
    setState(() {
      stale = true;
      data = null;
      busy = false;
      error = 'Contexte modifié. Ferme puis rouvre ce dossier.';
    });
  }

  @override
  void dispose() {
    generation++;
    widget.api.sessionVersion.removeListener(changed);
    widget.api.kitchenScope.removeListener(changed);
    super.dispose();
  }

  Future<void> load() async {
    final g = ++generation;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.api.get(path, authenticated: true);
      if (mounted && g == generation) {
        setState(() => data = Map<String, dynamic>.from(result));
      }
    } catch (e) {
      if (mounted && g == generation) setState(() => error = kitchenError(e));
    } finally {
      if (mounted && g == generation) setState(() => busy = false);
    }
  }

  Future<void> prepare() async {
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => OperationDialog(
        api: widget.api,
        record: const {},
        action: OperationAction(
          'Enregistrer la préparation',
          path,
          'privacy.prepare',
          const [reasonInput],
          defaults: {'expectedFingerprint': data!['fingerprint']},
          recoverable: true,
        ),
      ),
    );
    if (mounted && !stale && ok == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Préparation enregistrée. Aucune donnée effacée.'),
        ),
      );
      load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    const labels = {
      'addresses': 'Adresses',
      'orders': 'Commandes',
      'tickets': 'Conversations',
      'notes': 'Notes internes',
      'devices': 'Appareils',
      'quotes': 'Devis de commande',
      'files': 'Fichiers stockés',
      'consents': 'Preuves de consentement',
      'notifications': 'Notifications',
      'openOrders': 'Commandes actives',
      'openRefunds': 'Remboursements non clôturés',
      'openCakes': 'Devis gâteau ouverts',
      'subscriptions': 'Abonnements actifs',
      'groups': 'Groupes actifs',
    };
    return AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Text('Préparer l’anonymisation'),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (busy) const LinearProgressIndicator(),
              if (error != null)
                Semantics(liveRegion: true, child: Text(error!)),
              if (d != null) ...[
                Text(
                  accountDeletionLabel(d),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                Text(
                  'Données identifiées',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                for (final entry in labels.entries)
                  Text('${entry.value} : ${d['inventory'][entry.key]}'),
                const SizedBox(height: 16),
                Text(
                  'Conservation',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (d['policy'] == null)
                  const Text(
                    'Les durées et les catégories à conserver doivent être validées et configurées.',
                  ),
                for (final category in d['categories'] as List)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '${category['label']}${d['policy'] == null ? '' : ' · ${d['policy']['days'][category['key']]} jours'}',
                    ),
                  ),
                if (d['policy'] != null)
                  Text(
                    'Politique : ${d['policy']['version']} · ${d['policy']['approvalReference']}',
                  ),
                const SizedBox(height: 16),
                Text('${d['retainedNotice']}'),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (!stale && !busy)
          TextButton(onPressed: load, child: const Text('Recalculer')),
        if (!stale && !busy && d?['verified'] == true)
          FilledButton(
            onPressed: prepare,
            child: const Text('Enregistrer la préparation'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Fermer'),
        ),
      ],
    );
  }
}

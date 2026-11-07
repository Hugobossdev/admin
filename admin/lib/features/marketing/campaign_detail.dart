import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../shell/operation_actions.dart';
import '../shell/operation_form.dart';

const campaignLabels = {
  'DRAFT': 'Brouillon',
  'SCHEDULED': 'Planifiée',
  'RUNNING': 'En cours',
  'COMPLETED': 'Traitement terminé',
  'CANCELED': 'Annulée',
  'ARCHIVED': 'Archivée',
  'QUEUED': 'À préparer',
  'READY': 'Envois préparés',
  'SKIPPED_CONSENT': 'Accord retiré ou renouvelé',
  'SKIPPED_INACTIVE': 'Compte indisponible',
  'SKIPPED_COUPON': 'Coupon modifié ou indisponible',
  'SKIPPED_NO_DEVICE': 'Aucun appareil push actif',
  'PENDING': 'En attente',
  'PROCESSING': 'Envoi en cours',
  'SENT': 'Acceptés par le prestataire',
  'FAILED': 'Refusés par le prestataire',
  'INVALID_TARGET': 'Appareil indisponible',
  'UNKNOWN': 'Résultat inconnu — sans relance',
};

class CampaignDetail extends StatefulWidget {
  const CampaignDetail({super.key, required this.api, required this.id});
  final AdminApiClient api;
  final String id;
  @override
  State<CampaignDetail> createState() => _CampaignDetailState();
}

class _CampaignDetailState extends State<CampaignDetail> {
  Map<String, dynamic>? row, preview;
  String? error;
  bool busy = true;
  late final int session, revision;
  int generation = 0;
  String get path => '/admin/campaigns/${widget.id}';
  bool get current =>
      mounted &&
      session == widget.api.sessionVersion.value &&
      revision == widget.api.kitchenScope.revision &&
      widget.api.allows('marketing.read');
  @override
  void initState() {
    super.initState();
    session = widget.api.sessionVersion.value;
    revision = widget.api.kitchenScope.revision;
    widget.api.sessionVersion.addListener(changed);
    widget.api.kitchenScope.addListener(changed);
    unawaited(load());
  }

  void changed() {
    if (mounted) {
      setState(() {
        row = null;
        preview = null;
        generation++;
      });
    }
  }

  @override
  void dispose() {
    widget.api.sessionVersion.removeListener(changed);
    widget.api.kitchenScope.removeListener(changed);
    super.dispose();
  }

  Future<void> load() async {
    if (!current) return;
    final request = ++generation;
    setState(() {
      busy = true;
      error = null;
      preview = null;
    });
    try {
      final data = await widget.api.get(path, authenticated: true);
      if (!current || request != generation) return;
      row = Map<String, dynamic>.from(data as Map);
      if (row!['status'] == 'DRAFT') {
        final value = await widget.api.get(
          '$path/preview',
          authenticated: true,
        );
        if (!current || request != generation) return;
        preview = Map<String, dynamic>.from(value as Map);
      }
    } catch (e) {
      if (current && request == generation) {
        error = e is AdminApiException
            ? e.message
            : 'Campagne indisponible. Réessayez.';
      }
    }
    if (current && request == generation) setState(() => busy = false);
  }

  Future<void> act(OperationAction action) async {
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          OperationDialog(api: widget.api, action: action, record: row ?? {}),
    );
    if (current) await load();
  }

  Widget counts(String title, Map<String, dynamic> values) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 20),
      Text(title, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      if (values.isEmpty) const Text('Aucun résultat pour le moment.'),
      for (final item in values.entries)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(campaignLabels[item.key] ?? item.key)),
              const SizedBox(width: 12),
              Text('${item.value}'),
            ],
          ),
        ),
    ],
  );
  String date(dynamic value) => value == null
      ? '—'
      : value
            .toString()
            .replaceFirst('T', ' ')
            .replaceFirst('.000Z', ' UTC')
            .replaceFirst('Z', ' UTC');
  @override
  Widget build(BuildContext context) {
    final r = row;
    final canWrite = current && widget.api.allows('marketing.write');
    final version = {'expectedVersion': r?['version'] ?? 0};
    return Dialog(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 760,
          maxHeight: MediaQuery.sizeOf(context).height * .9,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Campagne',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Actualiser',
                    onPressed: current && !busy ? load : null,
                    icon: const Icon(Icons.refresh),
                  ),
                  IconButton(
                    tooltip: 'Fermer',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            if (!current)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Le contexte a changé. Fermez puis rouvrez cette campagne.',
                ),
              )
            else
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (busy) const LinearProgressIndicator(),
                      if (error != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      if (r != null) ...[
                        Text(
                          '${r['name']}',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${campaignLabels[r['status']] ?? r['status']}${r['archivedAt'] != null ? ' · Archivée' : ''}',
                        ),
                        const SizedBox(height: 20),
                        Text(
                          'Message',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${r['title']}',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 4),
                        SelectableText('${r['body']}'),
                        const SizedBox(height: 16),
                        Text(
                          r['audienceTag'] == null
                              ? 'Tous les clients ayant donné leur accord'
                              : 'Étiquette CRM : ${r['audienceTag']}',
                        ),
                        if (r['scheduledAt'] != null)
                          Text('Date prévue : ${date(r['scheduledAt'])}'),
                        if (r['completedAt'] != null)
                          Text('Fin du traitement : ${date(r['completedAt'])}'),
                        if (preview != null) ...[
                          const SizedBox(height: 20),
                          Text(
                            'Audience à confirmer',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '${preview!['eligible']} clients consentants, dont ${preview!['withPushDevice']} avec un appareil push actif.',
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'La validation fige cette audience. Le consentement sera vérifié à nouveau avant l’envoi. Aucun message ne part tant que le brouillon n’est pas validé.',
                          ),
                          if (preview!['eligible'] == 0)
                            const Padding(
                              padding: EdgeInsets.only(top: 8),
                              child: Text(
                                'Audience vide. Modifiez le ciblage ou attendez de nouveaux accords.',
                              ),
                            ),
                        ],
                        if (r['status'] != 'DRAFT' &&
                            r['status'] != 'ARCHIVED') ...[
                          counts(
                            'Clients de l’audience',
                            Map<String, dynamic>.from(
                              r['recipients'] as Map? ?? {},
                            ),
                          ),
                          counts(
                            'Envois par appareil',
                            Map<String, dynamic>.from(
                              r['deliveries'] as Map? ?? {},
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Notifications lues dans l’application : ${r['readInApp'] ?? 0}',
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Une acceptation par le prestataire ne prouve pas la réception sur l’appareil. Un résultat inconnu reste sans relance automatique.',
                          ),
                        ],
                        if (r['coupon'] is Map) ...[
                          const SizedBox(height: 20),
                          Text(
                            'Coupon ${r['coupon']['code']}',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text(
                            '${r['coupon']['usedCount']} utilisations sur ${r['coupon']['maxUses']}, toutes sources confondues.',
                          ),
                        ],
                        if (canWrite) ...[
                          const SizedBox(height: 24),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final pendingPath in [
                                path,
                                '$path/approve',
                                '$path/cancel',
                              ])
                                if (widget.api.pendingCatalogWrite(
                                      pendingPath,
                                    ) !=
                                    null)
                                  OutlinedButton(
                                    onPressed: busy
                                        ? null
                                        : () {
                                            final pending = widget.api
                                                .pendingCatalogWrite(
                                                  pendingPath,
                                                )!;
                                            act(
                                              OperationAction(
                                                'Vérifier la demande initiale',
                                                pendingPath,
                                                'marketing.write',
                                                const [],
                                                method: pending.method,
                                                recoverable: true,
                                                defaults: pending.body,
                                              ),
                                            );
                                          },
                                    child: const Text(
                                      'Vérifier une demande en attente',
                                    ),
                                  ),

                              if (r['status'] == 'DRAFT') ...[
                                OutlinedButton(
                                  onPressed: busy
                                      ? null
                                      : () => act(
                                          operationsFor(
                                            '/admin/campaigns',
                                            r,
                                            'ADMIN',
                                          ).first,
                                        ),
                                  child: const Text('Modifier le brouillon'),
                                ),
                                FilledButton(
                                  onPressed:
                                      busy ||
                                          preview == null ||
                                          preview!['eligible'] == 0
                                      ? null
                                      : () => act(
                                          OperationAction(
                                            'Valider la campagne',
                                            '$path/approve',
                                            'marketing.write',
                                            const [
                                              campaignScheduleInput,
                                              reasonInput,
                                            ],
                                            recoverable: true,
                                            defaults: {
                                              ...version,
                                              'audienceHash':
                                                  preview!['audienceHash'],
                                            },
                                          ),
                                        ),
                                  child: const Text('Valider et planifier'),
                                ),
                              ],
                              if ([
                                'SCHEDULED',
                                'RUNNING',
                              ].contains(r['status']))
                                OutlinedButton(
                                  onPressed: busy
                                      ? null
                                      : () => act(
                                          OperationAction(
                                            'Annuler les envois restants',
                                            '$path/cancel',
                                            'marketing.write',
                                            const [reasonInput],
                                            recoverable: true,
                                            defaults: version,
                                          ),
                                        ),
                                  child: const Text(
                                    'Annuler les envois restants',
                                  ),
                                ),
                              if ([
                                    'DRAFT',
                                    'COMPLETED',
                                    'CANCELED',
                                  ].contains(r['status']) &&
                                  r['archivedAt'] == null)
                                TextButton(
                                  onPressed: busy
                                      ? null
                                      : () => act(
                                          OperationAction(
                                            'Archiver la campagne',
                                            path,
                                            'marketing.write',
                                            const [reasonInput],
                                            method: 'DELETE',
                                            recoverable: true,
                                            defaults: version,
                                          ),
                                        ),
                                  child: const Text('Archiver'),
                                ),
                            ],
                          ),
                          if (['SCHEDULED', 'RUNNING'].contains(r['status']))
                            const Padding(
                              padding: EdgeInsets.only(top: 12),
                              child: Text(
                                'Une annulation bloque les prochains envois. Un message déjà en cours peut encore arriver.',
                              ),
                            ),
                        ],
                      ],
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

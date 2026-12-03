import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../shell/operation_records.dart';
import '../shell/text_prompt_dialog.dart';
import '../../ui/admin_tokens.dart';

/// Supervision technique. Tout provient de /admin/system/* ; aucune clé ni secret n'y transite.
class SystemPage extends StatefulWidget {
  const SystemPage({super.key, required this.api});
  final AdminApiClient api;
  @override
  State<SystemPage> createState() => _SystemPageState();
}

class _SystemPageState extends State<SystemPage> {
  Map<String, dynamic>? status, endpoints, consistency, events, failed, runs;
  String? error;
  bool loading = true, syncing = false, consistencyLoading = false;
  int eventsPage = 1;

  bool get canSync => widget.api.allows('system.write');

  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  Future<Map<String, dynamic>> read(String path) async {
    final data = await widget.api.get(path, authenticated: true);
    if (data is! Map<String, dynamic>) throw const FormatException();
    return data;
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final results = await Future.wait([
        read('/admin/system/status'),
        read('/admin/system/endpoints'),
        read('/admin/system/events?page=$eventsPage&limit=25'),
        read('/admin/system/failed-jobs'),
        read('/admin/system/sync-runs'),
      ]);
      if (!mounted) return;
      setState(() {
        status = results[0];
        endpoints = results[1];
        events = results[2];
        failed = results[3];
        runs = results[4];
      });
    } on AdminApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'Supervision indisponible.');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> runConsistency() async {
    setState(() {
      consistencyLoading = true;
      error = null;
    });
    try {
      final data = await read('/admin/system/consistency');
      if (mounted) setState(() => consistency = data);
    } on AdminApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted)
        setState(() => error = 'Contrôle de cohérence indisponible.');
    } finally {
      if (mounted) setState(() => consistencyLoading = false);
    }
  }

  Future<void> sync() async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => const TextPromptDialog(
        title: 'Relancer la synchronisation ?',
        detail: 'Republie les événements en attente ou restés sans traitement (100 au maximum). L’action est journalisée.',
        label: 'Motif obligatoire',
        action: 'Relancer',
      ),
    );
    if (text == null || !mounted) return;
    setState(() => syncing = true);
    try {
      final result = await widget.api.post(
        '/admin/system/sync',
        body: {'reason': text},
        authenticated: true,
      );
      if (!mounted) return;
      final data = result is Map ? result : const {};
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${data['enqueued'] ?? 0} événement(s) relancé(s), ${data['failed'] ?? 0} échec(s).',
          ),
        ),
      );
      await load();
    } on AdminApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted)
        setState(
          () => error =
              'Relance non confirmée. Vérifiez le journal avant de réessayer.',
        );
    } finally {
      if (mounted) setState(() => syncing = false);
    }
  }

  List<Map<String, dynamic>> list(Map<String, dynamic>? source, String key) =>
      source?[key] is List
      ? (source![key] as List).whereType<Map<String, dynamic>>().toList()
      : const [];

  String date(Object? value) {
    final parsed = DateTime.tryParse('${value ?? ''}');
    if (parsed == null) return '—';
    final local = parsed.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(local.day)}/${two(local.month)} ${two(local.hour)}:${two(local.minute)}';
  }

  Widget dot(bool ok, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(
        ok ? Icons.check_circle : Icons.error,
        size: 16,
        color: ok ? AdminColors.success : AdminColors.error,
      ),
      const SizedBox(width: 6),
      Flexible(
        child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
      ),
    ],
  );

  Widget block(
    String title,
    List<Widget> children, {
    List<Widget> actions = const [],
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                ...actions,
              ],
            ),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    ),
  );

  Widget line(Widget left, String right) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: left),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            right,
            textAlign: TextAlign.end,
            style: const TextStyle(fontSize: 12, color: AdminColors.muted),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (loading && status == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (error != null && status == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(error!, style: const TextStyle(color: AdminColors.error)),
            TextButton(onPressed: load, child: const Text('Réessayer')),
          ],
        ),
      );
    }
    final outbox = status?['outbox'] is Map<String, dynamic>
        ? status!['outbox'] as Map<String, dynamic>
        : const <String, dynamic>{};
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Supervision API',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              OutlinedButton.icon(
                onPressed: loading ? null : load,
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Actualiser'),
              ),
              if (canSync)
                FilledButton.icon(
                  onPressed: syncing ? null : sync,
                  icon: const Icon(Icons.sync, size: 18),
                  label: Text(
                    syncing ? 'Relance…' : 'Relancer la synchronisation',
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Relevé du ${date(status?['generatedAt'])}. Les clés et secrets ne sont jamais transmis à cet écran.',
            style: const TextStyle(fontSize: 12, color: AdminColors.muted),
          ),
          const SizedBox(height: 14),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                error!,
                style: const TextStyle(color: AdminColors.error),
              ),
            ),
          block('Connexions', [
            for (final item in list(status, 'dependencies'))
              line(
                dot(item['status'] == 'up', '${item['name']}'),
                item['status'] != 'up'
                    ? 'Indisponible'
                    : item['latencyMs'] != null
                    ? '${item['latencyMs']} ms'
                    : 'Vu ${date(item['lastSeenAt'])}',
              ),
          ]),
          block('Intégrations', [
            for (final item in list(status, 'integrations'))
              line(
                dot(
                  item['configured'] == true,
                  '${item['name']} (${item['mode']})',
                ),
                item['configured'] == true ? 'Configuré' : 'Non configuré',
              ),
          ]),
          block('Réponses des endpoints', [
            for (final item in list(endpoints, 'items'))
              line(
                dot(item['ok'] == true, '${item['name']}'),
                '${item['httpStatus'] ?? 'sans réponse'} · ${item['latencyMs']} ms',
              ),
          ]),
          block('Synchronisation', [
            line(
              const Text('Dernière publication'),
              date(outbox['lastPublishedAt']),
            ),
            line(
              const Text('En attente de publication'),
              '${outbox['pending'] ?? 0}',
            ),
            line(
              const Text('Publiés sans traitement'),
              '${outbox['unprocessed'] ?? 0}',
            ),
            line(
              const Text('Webhooks de paiement (24 h)'),
              '${status?['webhooks24h'] ?? 0}',
            ),
            line(
              const Text('Envois push en échec'),
              '${status?['failedPush'] ?? 0}',
            ),
            for (final q in list(status, 'queues'))
              line(
                Text('File ${q['name']}'),
                q['available'] == true
                    ? '${q['waiting']} en attente · ${q['active']} en cours · ${q['failed']} en échec'
                    : 'Indisponible',
              ),
            if (list(runs, 'items').isNotEmpty) const Divider(),
            for (final run in list(runs, 'items').take(5))
              line(
                Text('${run['actorName']} : ${run['reason']}'),
                '${date(run['createdAt'])} · ${run['after'] is Map ? (run['after'] as Map)['enqueued'] : 0} relancé(s)',
              ),
          ]),
          block(
            'Écarts API et base de données',
            [
              if (consistency == null)
                const Text(
                  'Lance le contrôle pour comparer l’API publique, la base et les compteurs.',
                ),
              if (consistency != null) ...[
                line(
                  const Text('Actifs en base / disponibles'),
                  '${(consistency!['database'] as Map?)?['activeProducts']} / ${(consistency!['database'] as Map?)?['availableProducts']}',
                ),
                line(
                  const Text('Visibles dans l’API publique'),
                  '${(consistency!['api'] as Map?)?['count'] ?? 'injoignable'}',
                ),
                for (final c in list(consistency, 'checks'))
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: dot(
                      c['count'] == 0,
                      '${c['label']} : ${c['count']}',
                    ),
                    children: [
                      for (final s
                          in (c['samples'] is List
                                  ? c['samples'] as List
                                  : const [])
                              .whereType<Map>())
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              '${s['label']}',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ),
                      if ((c['count'] is int ? c['count'] as int : 0) > 10)
                        const Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Dix premiers affichés.',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                    ],
                  ),
              ],
            ],
            actions: [
              OutlinedButton(
                onPressed: consistencyLoading ? null : runConsistency,
                child: Text(
                  consistencyLoading ? 'Contrôle…' : 'Lancer le contrôle',
                ),
              ),
            ],
          ),
          block('Tâches en échec', [
            if (list(failed, 'items').isEmpty)
              const Text('Aucune tâche en échec conservée.'),
            for (final job in list(failed, 'items'))
              line(
                Text('${job['queue']} · ${job['name']} : ${job['message']}'),
                '${date(job['failedAt'])} · ${job['attempts']} essai(s)',
              ),
          ]),
          block('Journal d’exécution', [
            if (list(events, 'items').isEmpty) const Text('Aucun événement.'),
            for (final event in list(events, 'items'))
              line(
                dot(
                  (event['processed'] is List &&
                      (event['processed'] as List).isNotEmpty),
                  displayValue(event['eventType']),
                ),
                '${date(event['occurredAt'])} · ${event['publishedAt'] == null
                    ? 'non publié'
                    : (event['processed'] is List && (event['processed'] as List).isNotEmpty)
                    ? 'traité'
                    : 'publié, non traité'}',
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: eventsPage > 1 && !loading
                      ? () {
                          eventsPage--;
                          load();
                        }
                      : null,
                  child: const Text('Précédent'),
                ),
                Text('Page $eventsPage'),
                TextButton(
                  onPressed: events?['hasMore'] == true && !loading
                      ? () {
                          eventsPage++;
                          load();
                        }
                      : null,
                  child: const Text('Suivant'),
                ),
              ],
            ),
          ]),
        ],
      ),
    );
  }
}

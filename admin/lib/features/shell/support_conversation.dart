import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import 'operation_actions.dart';
import 'operation_form.dart';
import 'operation_records.dart';

class SupportConversation extends StatefulWidget {
  const SupportConversation({
    super.key,
    required this.api,
    required this.id,
    required this.detail,
    this.isAdmin = false,
  });
  final AdminApiClient api;
  final String id;
  final dynamic detail;
  final bool isAdmin;
  @override
  State<SupportConversation> createState() => _SupportConversationState();
}

class _SupportConversationState extends State<SupportConversation> {
  dynamic currentDetail;
  List<Map<String, dynamic>> messages = [];
  bool loading = true, more = false;
  int generation = 0;
  final cursors = <String?>[null];
  String? nextCursor;
  String? error;
  @override
  void initState() {
    super.initState();
    currentDetail = widget.detail;
    unawaited(load());
  }

  @override
  void dispose() {
    generation++;
    super.dispose();
  }

  Future<void> load() async {
    final version = ++generation;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final data = await widget.api.get(
        '/support/tickets/${widget.id}/messages?limit=25${cursors.last == null ? '' : '&cursor=${Uri.encodeQueryComponent(cursors.last!)}'}',
        authenticated: true,
      );
      if (data is! Map ||
          data['items'] is! List ||
          (data['nextCursor'] != null && data['nextCursor'] is! String)) {
        throw const FormatException();
      }
      if (!mounted || version != generation) return;
      messages = (data['items'] as List).cast<Map<String, dynamic>>();
      nextCursor = data['nextCursor'] as String?;
      more = nextCursor != null;
    } catch (e) {
      if (mounted && version == generation) {
        error = e is AdminApiException
            ? e.message
            : 'Conversation indisponible.';
      }
    }
    if (mounted && version == generation) setState(() => loading = false);
  }

  Future<void> act(OperationAction action) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          OperationDialog(api: widget.api, action: action, record: const {}),
    );
    if (result == true && mounted) {
      cursors
        ..clear()
        ..add(null);
      try {
        final refreshed = await widget.api.get(
          '/admin/support/tickets/${widget.id}',
          authenticated: true,
        );
        if (!mounted) return;
        currentDetail = refreshed;
      } catch (e) {
        if (!mounted) return;
        setState(
          () => error = e is AdminApiException
              ? e.message
              : 'Relis le dossier pour vérifier le résultat.',
        );
        return;
      }
      await load();
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Conversation assistance'),
    content: SizedBox(
      width: 600,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RecordDetails(data: currentDetail),
            if (error != null) Text(error!),
            if (loading) const LinearProgressIndicator(),
            for (final m in messages)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: RecordDetails(data: m),
                ),
              ),
            Wrap(
              children: [
                TextButton(
                  onPressed: !loading && cursors.length > 1
                      ? () {
                          cursors.removeLast();
                          unawaited(load());
                        }
                      : null,
                  child: const Text('Précédent'),
                ),
                TextButton(
                  onPressed: !loading && more
                      ? () {
                          cursors.add(nextCursor);
                          unawaited(load());
                        }
                      : null,
                  child: const Text('Suivant'),
                ),
                TextButton(
                  onPressed: loading ? null : load,
                  child: const Text('Actualiser'),
                ),
              ],
            ),
            if (widget.api.allows('support.write'))
              Wrap(
                spacing: 8,
                children: [
                  FilledButton(
                    onPressed: () => act(
                      OperationAction(
                        'Répondre',
                        '/support/tickets/${widget.id}/messages',
                        'support.write',
                        const [
                          OperationInput('body', 'Message', type: 'multiline'),
                        ],
                      ),
                    ),
                    child: const Text('Répondre'),
                  ),
                  OutlinedButton(
                    onPressed: () => act(
                      OperationAction(
                        'Changer le statut',
                        '/support/tickets/${widget.id}/status',
                        'support.write',
                        const [
                          OperationInput(
                            'status',
                            'Statut',
                            choices: ['OPEN', 'IN_PROGRESS', 'RESOLVED'],
                          ),
                        ],
                        method: 'PATCH',
                      ),
                    ),
                    child: const Text('Changer le statut'),
                  ),
                  if (widget.isAdmin &&
                      currentDetail is Map &&
                      currentDetail['accountRequest'] is Map &&
                      [
                        'RECEIVED',
                        'VERIFIED',
                      ].contains(currentDetail['accountRequest']['stage']))
                    OutlinedButton(
                      onPressed: () => act(
                        OperationAction(
                          'Revue de la demande de compte',
                          '/admin/support/tickets/${widget.id}/account-review',
                          'support.write',
                          [reasonInput],
                          defaults: {
                            'stage':
                                currentDetail['accountRequest']['stage'] ==
                                    'RECEIVED'
                                ? 'VERIFIED'
                                : 'PROCESSING',
                          },
                        ),
                      ),
                      child: const Text(
                        'Consigner la prochaine étape de revue',
                      ),
                    ),
                ],
              ),
          ],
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

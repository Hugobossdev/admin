import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../core/payout_api.dart';
import '../../core/payout_actions.dart';
import '../../core/payout_proofs.dart';
import '../../core/proof_file.dart';
import '../../core/pick_proof.dart';
import 'payout_proof_viewer.dart';

const _actions = {
  'approve': 'Approuver la demande',
  'process': 'Passer en traitement',
  'reject': 'Rejeter la demande',
  'confirm_paid': 'Enregistrer le paiement effectué',
};

class PayoutActionPanel extends StatefulWidget {
  const PayoutActionPanel({
    required this.api,
    required this.payout,
    required this.onChanged,
    this.pick = pickProof,
    this.put = putPayoutProof,
    super.key,
  });
  final AdminApiClient api;
  final DriverPayout payout;
  final Future<void> Function() onChanged;
  final Future<ProofFile?> Function() pick;
  final Future<void> Function(PayoutProofUpload, ProofFile) put;
  @override
  State<PayoutActionPanel> createState() => _PayoutActionPanelState();
}

class _PayoutActionPanelState extends State<PayoutActionPanel> {
  final reason = TextEditingController(), reference = TextEditingController();
  late final PayoutActions store;
  String? action, error, proofId, uploadedId, fileName;
  String method = 'bank_transfer';
  DateTime paidAt = DateTime.now();
  bool acknowledged = false, uploading = false, selecting = false;
  int revision = 0;
  @override
  void initState() {
    super.initState();
    store = widget.api.payoutActions;
    store.pending(widget.payout.id);
    store.addListener(_changed);
    widget.api.sessionVersion.addListener(_sessionChanged);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _sessionChanged() {
    revision++;
    reason.clear();
    reference.clear();
    if (mounted) {
      setState(() {
        proofId = null;
        uploadedId = null;
        fileName = null;
        uploading = false;
        selecting = false;
      });
    }
  }

  @override
  void dispose() {
    revision++;
    store.removeListener(_changed);
    widget.api.sessionVersion.removeListener(_sessionChanged);
    reason.dispose();
    reference.dispose();
    super.dispose();
  }

  bool get frozen =>
      uploading ||
      store.busy(widget.payout.id) ||
      store.pending(widget.payout.id) != null;
  Future<void> _choose() async {
    final current = revision;
    setState(() {
      uploading = true;
      selecting = true;
      error = null;
    });
    try {
      final file = await widget.pick();
      if (!mounted || current != revision || file == null) return;
      setState(() => selecting = false);
      file.validate();
      final upload = await widget.api.preparePayoutProof(
        widget.payout.id,
        file,
      );
      if (!mounted || current != revision) return;
      await widget.put(upload, file);
      if (!mounted || current != revision) return;
      uploadedId = upload.fileId;
      fileName = file.name;
      await _complete(current);
    } catch (e) {
      if (mounted && current == revision) {
        setState(
          () => error = e is AdminApiException
              ? e.message
              : e is FormatException
              ? e.message.toString()
              : 'Dépôt interrompu. Réessaie.',
        );
      }
    } finally {
      if (mounted && current == revision) {
        setState(() {
          uploading = false;
          selecting = false;
        });
      }
    }
  }

  Future<void> _complete(int current) async {
    final value = await widget.api.completePayoutProof(
      widget.payout.id,
      uploadedId!,
    );
    if (mounted && current == revision) setState(() => proofId = value);
  }

  Future<void> _retryComplete() async {
    final current = revision;
    setState(() {
      uploading = true;
      error = null;
    });
    try {
      await _complete(current);
    } catch (e) {
      if (mounted && current == revision) {
        setState(
          () => error = e is AdminApiException
              ? e.message
              : 'Vérification indisponible. Réessaie.',
        );
      }
    } finally {
      if (mounted && current == revision) setState(() => uploading = false);
    }
  }

  Future<void> _date() async {
    final now = DateTime.now();
    final created = widget.payout.createdAt.toLocal();
    final selected = await showDatePicker(
      context: context,
      initialDate: paidAt.isBefore(created) ? created : paidAt,
      firstDate: created,
      lastDate: now.isAfter(created) ? now : created,
    );
    if (!mounted || selected == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(paidAt),
    );
    if (!mounted || time == null) return;
    setState(
      () => paidAt = DateTime(
        selected.year,
        selected.month,
        selected.day,
        time.hour,
        time.minute,
      ),
    );
  }

  Future<void> _submit() async {
    final selected = action;
    if (selected == null || frozen) return;
    setState(() => error = null);
    final normalized = reference.text
        .replaceAll(RegExp(r'\s'), '')
        .toUpperCase();
    if (selected == 'confirm_paid' &&
        (!acknowledged ||
            proofId == null ||
            !RegExp(r'^[A-Z0-9][A-Z0-9._:/-]{2,119}$').hasMatch(normalized) ||
            paidAt.isBefore(widget.payout.createdAt) ||
            paidAt.isAfter(DateTime.now().add(const Duration(seconds: 60))))) {
      setState(
        () => error = 'Vérifie la référence (3 à 120 caractères), la date, le justificatif et la confirmation du paiement externe.',
      );
      return;
    }
    try {
      await store.submit(
        widget.payout,
        selected,
        reason.text,
        payment: selected == 'confirm_paid'
            ? {
                'amount': widget.payout.amount,
                'paymentReference': normalized,
                'paymentMethod': method,
                'paidAt': paidAt.toUtc().toIso8601String(),
                'proofFileId': proofId,
              }
            : const {},
      );
      if (mounted) await widget.onChanged();
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is AdminApiException
              ? e.message
              : 'Réponse perdue. Relis le reçu avant toute nouvelle action.',
        );
      }
    }
  }

  Future<void> _recover(bool retry) async {
    setState(() => error = null);
    try {
      final found = await store.recover(widget.payout.id, retry: retry);
      if (!mounted) return;
      if (found) {
        await widget.onChanged();
      } else {
        setState(
          () => error = 'Aucun reçu confirmé pour le moment. La demande reste figée ; tu peux la rejouer à l’identique.',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is AdminApiException
              ? e.message
              : 'Reprise indisponible. La demande reste conservée.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.api.allows('finance.payout')) {
      return const Text(
        'Consultation financière : ton profil ne permet pas de valider un règlement ni d’ouvrir sa preuve.',
      );
    }
    final pending = store.pending(widget.payout.id);
    final available =
        {
          'REQUESTED': ['approve', 'reject'],
          'APPROVED': ['process', 'reject'],
          'PROCESSING': ['confirm_paid'],
        }[widget.payout.status] ??
        <String>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (error != null)
          Text(error!, style: const TextStyle(color: Color(0xFFD94A55))),
        if (store.journalError != null) Text(store.journalError!),
        if (pending != null) ...[
          const Text(
            'Demande en attente de rapprochement. Son contenu est conservé ; aucune nouvelle validation autorisée.',
          ),
          Text(
            '${_actions[pending.body['action']] ?? 'Validation'} · motif : ${pending.body['reason']}',
          ),
          if (pending.body['paymentReference'] != null)
            Text(
              'Référence conservée : ${pending.body['paymentReference']} · ${pending.body['amount']} FCFA',
            ),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton(
                onPressed: store.busy(widget.payout.id)
                    ? null
                    : () => _recover(false),
                child: const Text('Relire le reçu'),
              ),
              OutlinedButton(
                onPressed: store.busy(widget.payout.id)
                    ? null
                    : () => _recover(true),
                child: const Text('Réessayer la même demande'),
              ),
            ],
          ),
        ] else if (available.isNotEmpty) ...[
          const Text(
            'Validation manuelle · aucun transfert d’argent déclenché ici.',
          ),
          if (widget.payout.status == 'APPROVED')
            const Text(
              'Passe en traitement avant d’effectuer le paiement externe. Après cette étape, aucun rejet ne sera possible ici.',
            ),
          DropdownButtonFormField<String>(
            initialValue: action,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Action'),
            items: [
              for (final value in available)
                DropdownMenuItem(value: value, child: Text(_actions[value]!)),
            ],
            onChanged: frozen
                ? null
                : (value) => setState(() => action = value),
          ),
          TextField(
            controller: reason,
            enabled: !frozen,
            maxLength: 500,
            decoration: const InputDecoration(
              labelText: 'Motif (3 à 500 caractères)',
            ),
          ),
          if (action == 'confirm_paid') ...[
            Text('Montant à enregistrer : ${widget.payout.amount} FCFA'),
            TextField(
              controller: reference,
              enabled: !frozen,
              maxLength: 120,
              decoration: const InputDecoration(
                labelText: 'Référence du paiement externe',
              ),
            ),
            DropdownButtonFormField<String>(
              initialValue: method,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Moyen de paiement'),
              items: const [
                DropdownMenuItem(
                  value: 'bank_transfer',
                  child: Text('Virement bancaire'),
                ),
                DropdownMenuItem(
                  value: 'mobile_money',
                  child: Text('Mobile money'),
                ),
                DropdownMenuItem(value: 'cash', child: Text('Espèces')),
              ],
              onChanged: frozen
                  ? null
                  : (value) => setState(() => method = value!),
            ),
            OutlinedButton(
              onPressed: frozen ? null : _date,
              child: Text(
                'Date du paiement : ${paidAt.toLocal().toString().substring(0, 16)} (heure locale)',
              ),
            ),
            if (proofId == null && uploadedId == null)
              OutlinedButton(
                onPressed: frozen ? null : _choose,
                child: const Text(
                  'Déposer le justificatif (PDF, PNG, JPEG · 5 Mio max.)',
                ),
              ),
            if (uploadedId != null && proofId == null) ...[
              const Text(
                'Fichier déposé ; vérification serveur non confirmée. Aucun paiement ne peut être enregistré.',
              ),
              OutlinedButton(
                onPressed: frozen ? null : _retryComplete,
                child: const Text('Réessayer la vérification du justificatif'),
              ),
            ],
            if (proofId != null) ...[
              Text('Justificatif vérifié : ${fileName ?? 'document privé'}'),
              const Text(
                'La vérification technique du fichier ne certifie pas l’authenticité bancaire.',
              ),
              PayoutProofViewer(
                api: widget.api,
                payoutId: widget.payout.id,
                fileId: proofId!,
              ),
              TextButton(
                onPressed: frozen
                    ? null
                    : () => setState(() {
                        proofId = null;
                        uploadedId = null;
                        fileName = null;
                      }),
                child: const Text('Remplacer le justificatif'),
              ),
            ],
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: acknowledged,
              onChanged: frozen
                  ? null
                  : (value) => setState(() => acknowledged = value ?? false),
              title: const Text(
                'Je confirme que le paiement a déjà été effectué hors de l’application et correspond à cette référence et ce justificatif.',
              ),
            ),
          ],
          FilledButton(
            onPressed: frozen || action == null || store.journalError != null
                ? null
                : _submit,
            child: Text(
              selecting
                  ? 'Sélection du justificatif…'
                  : uploading
                  ? 'Dépôt en cours…'
                  : 'Confirmer la validation',
            ),
          ),
        ],
        if (widget.payout.proofFileId != null && widget.payout.status == 'PAID')
          PayoutProofViewer(
            api: widget.api,
            payoutId: widget.payout.id,
            fileId: widget.payout.proofFileId!,
          ),
        if (available.isEmpty &&
            pending == null &&
            widget.payout.proofFileId == null)
          const Text('Aucune action disponible pour cet état.'),
      ],
    );
  }
}

import 'package:flutter/material.dart';

import '../../../core/money.dart';
import 'order_vocabulary.dart';
import '../../../ui/admin_tokens.dart';

/// Motif normalisé + texte libre (obligatoire pour « Autre »).
class OrderReasonDraft {
  const OrderReasonDraft({
    required this.code,
    required this.text,
    this.refundAmount,
    this.returnMeals,
  });
  final String code;
  final String text;
  final int? refundAmount;

  /// Nul quand aucun choix n'était à faire.
  final bool? returnMeals;
}

/// Confirmation d'une commande en attente : envoi au KDS.
Future<String?> showAcceptOrderDialog(BuildContext context, String orderLabel) {
  final note = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Confirmer la commande'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$orderLabel sera transmise à la cuisine et le client sera '
              'informé de la confirmation.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: note,
              maxLength: 500,
              decoration: const InputDecoration(
                labelText: 'Note interne (facultative)',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Retour'),
        ),
        FilledButton.icon(
          onPressed: () => Navigator.pop(dialogContext, note.text.trim()),
          icon: const Icon(Icons.check),
          label: const Text('Confirmer et envoyer en cuisine'),
        ),
      ],
    ),
  ).whenComplete(note.dispose);
}

/// Refus ou annulation : motif obligatoire, montant à rembourser optionnel.
Future<OrderReasonDraft?> showOrderReasonDialog(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  required String explanation,
  int? refundableAmount,
  int includedMeals = 0,
  bool returnMealsByDefault = true,
}) => showDialog<OrderReasonDraft>(
  context: context,
  builder: (_) => _OrderReasonDialog(
    title: title,
    confirmLabel: confirmLabel,
    explanation: explanation,
    refundableAmount: refundableAmount,
    includedMeals: includedMeals,
    returnMealsByDefault: returnMealsByDefault,
  ),
);

class _OrderReasonDialog extends StatefulWidget {
  const _OrderReasonDialog({
    required this.title,
    required this.confirmLabel,
    required this.explanation,
    this.refundableAmount,
    required this.includedMeals,
    required this.returnMealsByDefault,
  });
  final String title;
  final String confirmLabel;
  final String explanation;
  final int? refundableAmount;

  /// Repas inclus que l'équipe peut choisir de garder ; 0 : rien à choisir.
  final int includedMeals;
  final bool returnMealsByDefault;

  @override
  State<_OrderReasonDialog> createState() => _OrderReasonDialogState();
}

class _OrderReasonDialogState extends State<_OrderReasonDialog> {
  String? code;
  bool? returnChoice;
  bool get returnMeals =>
      returnChoice ??
      (widget.returnMealsByDefault && code != 'CUSTOMER_UNREACHABLE');
  final text = TextEditingController();
  late final amount = TextEditingController(
    text: widget.refundableAmount == null ? '' : '${widget.refundableAmount}',
  );
  String? error;

  @override
  void dispose() {
    text.dispose();
    amount.dispose();
    super.dispose();
  }

  void _submit() {
    if (code == null) {
      setState(() => error = 'Choisissez un motif.');
      return;
    }
    if (code == 'OTHER' && text.text.trim().length < 3) {
      setState(() => error = 'Précisez le motif (3 caractères minimum).');
      return;
    }
    if (widget.includedMeals > 0 &&
        !returnMeals &&
        code != 'CUSTOMER_UNREACHABLE' &&
        text.text.trim().length < 3) {
      setState(() => error = 'Précisez pourquoi les repas ne sont pas rendus.');
      return;
    }
    int? refund;
    final maximum = widget.refundableAmount;
    if (maximum != null) {
      refund = int.tryParse(amount.text.replaceAll(' ', '').trim());
      if (refund == null || refund < 0 || refund > maximum) {
        setState(
          () =>
              error = 'Montant à rembourser entre 0 et ${formatXof(maximum)}.',
        );
        return;
      }
    }
    Navigator.pop(
      context,
      OrderReasonDraft(
        code: code!,
        text: text.text.trim(),
        // Le serveur rembourse le solde par défaut : on n'envoie le montant que s'il est réduit.
        refundAmount: maximum != null && refund != maximum ? refund : null,
        returnMeals: widget.includedMeals > 0 ? returnMeals : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 460,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.explanation),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: code,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Motif'),
              items: [
                for (final entry in cancelReasons.entries)
                  DropdownMenuItem(value: entry.key, child: Text(entry.value)),
              ],
              onChanged: (value) => setState(() {
                code = value;
                error = null;
              }),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: text,
              minLines: 2,
              maxLines: 4,
              maxLength: 1000,
              decoration: InputDecoration(
                labelText: code == 'OTHER'
                    ? 'Précision obligatoire'
                    : 'Précision (facultative)',
              ),
            ),
            if (widget.includedMeals > 0)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(
                  widget.includedMeals == 1
                      ? 'Rendre le repas inclus'
                      : 'Rendre les ${widget.includedMeals} repas inclus',
                ),
                value: returnMeals,
                onChanged: (value) => setState(() {
                  returnChoice = value;
                  error = null;
                }),
              ),
            if (widget.refundableAmount != null) ...[
              const SizedBox(height: 6),
              TextField(
                controller: amount,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Montant à rembourser (XOF)',
                  helperText:
                      'Par défaut : la totalité payée restante, '
                      '${formatXof(widget.refundableAmount!)}.',
                ),
              ),
            ],
            if (error != null) ...[
              const SizedBox(height: 10),
              Text(error!, style: const TextStyle(color: AdminColors.error)),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Retour'),
      ),
      FilledButton(
        style: FilledButton.styleFrom(backgroundColor: AdminColors.error),
        onPressed: _submit,
        child: Text(widget.confirmLabel),
      ),
    ],
  );
}

/// Remboursement hors annulation (montant borné par le serveur).
Future<({int amount, String reason})?> showRefundDialog(
  BuildContext context,
  int maximum,
) => showDialog<({int amount, String reason})>(
  context: context,
  builder: (_) => _RefundDialog(maximum: maximum),
);

class _RefundDialog extends StatefulWidget {
  const _RefundDialog({required this.maximum});
  final int maximum;
  @override
  State<_RefundDialog> createState() => _RefundDialogState();
}

class _RefundDialogState extends State<_RefundDialog> {
  late final amount = TextEditingController(text: '${widget.maximum}');
  final reason = TextEditingController();
  String? error;

  @override
  void dispose() {
    amount.dispose();
    reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Rembourser le client'),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: amount,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Montant (maximum ${formatXof(widget.maximum)})',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: reason,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Motif obligatoire'),
          ),
          if (error != null) ...[
            const SizedBox(height: 10),
            Text(error!, style: const TextStyle(color: AdminColors.error)),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Retour'),
      ),
      FilledButton(
        onPressed: () {
          final value = int.tryParse(amount.text.replaceAll(' ', '').trim());
          if (value == null || value < 1 || value > widget.maximum) {
            setState(() => error = 'Montant invalide.');
            return;
          }
          if (reason.text.trim().length < 3) {
            setState(() => error = 'Motif obligatoire (3 caractères minimum).');
            return;
          }
          Navigator.pop(context, (amount: value, reason: reason.text.trim()));
        },
        child: const Text('Rembourser'),
      ),
    ],
  );
}

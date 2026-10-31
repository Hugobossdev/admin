import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/admin_api.dart';
import '../../core/admin_security_api.dart';
import 'enrollment.dart';

class StaffAccessDialog extends StatefulWidget {
  const StaffAccessDialog({
    super.key,
    required this.api,
    required this.memberId,
    required this.name,
  });
  final AdminApiClient api;
  final String memberId, name;
  @override
  State<StaffAccessDialog> createState() => _StaffAccessDialogState();
}

class _StaffAccessDialogState extends State<StaffAccessDialog> {
  final form = GlobalKey<FormState>();
  final password = TextEditingController(),
      totp = TextEditingController(),
      reason = TextEditingController();
  AdminSecurityState? state;
  AdminInvitation? invitation;
  String? error;
  bool busy = false, loading = true, verified = false, stale = false;
  @override
  void initState() {
    super.initState();
    widget.api.sessionVersion.addListener(sessionChanged);
    load();
  }

  void sessionChanged() {
    if (mounted) {
      setState(() {
        stale = true;
        invitation = null;
        password.clear();
        totp.clear();
      });
    }
  }

  @override
  void dispose() {
    widget.api.sessionVersion.removeListener(sessionChanged);
    password.dispose();
    totp.dispose();
    reason.dispose();
    super.dispose();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await widget.api.fetchSecurity(memberId: widget.memberId);
      if (mounted && !stale) setState(() => state = result);
    } catch (e) {
      if (mounted && !stale) setState(() => error = securityError(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> submit({bool cancel = false}) async {
    if (busy ||
        loading ||
        stale ||
        !widget.api.allows('iam.manage') ||
        !form.currentState!.validate()) {
      return;
    }
    if (!verified) {
      setState(
        () => error =
            'Confirme la vérification de l’identité avant cette action.',
      );
      return;
    }
    final recover = state!.mfaConfigured || state!.recoveryPending;
    setState(() {
      busy = true;
      error = null;
      invitation = null;
    });
    try {
      final body = {
        'password': password.text,
        'totp': totp.text.trim(),
        'reason': reason.text.trim(),
        'identityVerified': true,
        'recover': recover,
      };
      if (cancel) {
        await widget.api.cancelEnrollment(widget.memberId, body);
      } else {
        final result = await widget.api.issueEnrollment(widget.memberId, body);
        if (mounted && !stale) setState(() => invitation = result);
      }
      if (mounted && !stale) {
        password.clear();
        totp.clear();
        form.currentState?.reset();
        verified = false;
        await load();
      }
    } catch (e) {
      if (mounted && !stale) {
        setState(
          () => error = uncertainSecurity(e)
              ? 'Résultat incertain. Relis l’état ; si le code est perdu, émets-en un nouveau avec un nouveau code MFA. L’ancien sera invalidé.'
              : securityError(e),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked = busy || loading || stale;
    final recover =
        state?.mfaConfigured == true || state?.recoveryPending == true;
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        title: Text('Accès de ${widget.name}'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (loading || busy) const LinearProgressIndicator(),
                  if (stale)
                    const Text('La session a changé. Ferme cette fenêtre.'),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    ),
                  if (state != null) ...[
                    Text(
                      state!.recoveryPending
                          ? 'Accès bloqué pendant la récupération.'
                          : state!.mfaConfigured
                          ? 'MFA configuré.'
                          : 'MFA à configurer avant la première connexion.',
                    ),
                    if (state!.enrollmentState != null)
                      Text(
                        'Demande : ${const {'ISSUED': 'code à remettre', 'OPENED': 'ouverte par le membre', 'COMPLETED': 'terminée', 'CANCELLED': 'annulée', 'EXPIRED': 'expirée'}[state!.enrollmentState] ?? state!.enrollmentState}',
                      ),
                    if (recover)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          'Une récupération bloque l’ancien accès et révoque les sessions. Le membre devra terminer le nouveau MFA. Annuler le code ne débloque pas le compte.',
                        ),
                      ),
                    if (invitation != null) ...[
                      const SizedBox(height: 16),
                      const Text(
                        'Code à remettre personnellement',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const Text(
                        'Aucun message n’a été envoyé. Le code ne pourra plus être affiché après fermeture.',
                      ),
                      Text(
                        'Expiration : ${securityTime(invitation!.expiresAt)}',
                      ),
                      const SizedBox(height: 8),
                      SelectableText(invitation!.token),
                      TextButton.icon(
                        onPressed: locked
                            ? null
                            : () => Clipboard.setData(
                                ClipboardData(text: invitation!.token),
                              ),
                        icon: const Icon(Icons.copy),
                        label: const Text('Copier le code de remise'),
                      ),
                      const Text(
                        'Le membre ouvre « Activer mon accès » sur l’écran de connexion, puis saisit son email et ce code.',
                      ),
                    ],
                    const SizedBox(height: 20),
                    securityInput(
                      reason,
                      'Motif',
                      min: 3,
                      max: 500,
                      enabled: !locked,
                    ),
                    securityInput(
                      password,
                      'Ton mot de passe',
                      secret: true,
                      enabled: !locked,
                    ),
                    securityInput(
                      totp,
                      'Ton code MFA actuel',
                      totp: true,
                      enabled: !locked,
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: const Text(
                        'J’ai vérifié l’identité du membre et le destinataire de la remise.',
                      ),
                      value: verified,
                      onChanged: locked
                          ? null
                          : (value) => setState(() => verified = value == true),
                    ),
                    const Text(
                      'Après une connexion ou une action MFA, attends le prochain code à 6 chiffres : un code déjà utilisé est refusé.',
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context, true),
            child: const Text('Fermer'),
          ),
          TextButton(
            onPressed: locked ? null : load,
            child: const Text('Relire l’état'),
          ),
          if (state?.enrollmentState == 'ISSUED' ||
              state?.enrollmentState == 'OPENED')
            TextButton(
              onPressed: locked ? null : () => submit(cancel: true),
              child: const Text('Annuler le code'),
            ),
          if (state != null)
            FilledButton(
              onPressed: locked ? null : submit,
              child: Text(
                recover ? 'Préparer la récupération' : 'Émettre un code',
              ),
            ),
        ],
      ),
    );
  }
}

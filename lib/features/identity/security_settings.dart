import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../core/admin_security_api.dart';
import 'enrollment.dart';

class AdminSecuritySettings extends StatefulWidget {
  const AdminSecuritySettings({super.key, required this.api});
  final AdminApiClient api;
  @override
  State<AdminSecuritySettings> createState() => _AdminSecuritySettingsState();
}

class _AdminSecuritySettingsState extends State<AdminSecuritySettings> {
  List<AdminPersonalSession> sessions = [];
  AdminSecurityState? state;
  String? error;
  bool loading = true, busy = false;
  int generation = 0;
  @override
  void initState() {
    super.initState();
    widget.api.sessionVersion.addListener(sessionChanged);
    load();
  }

  void sessionChanged() {
    generation++;
    if (mounted) {
      setState(() {
        sessions = [];
        state = null;
        error = 'La session a changé. Recharge les paramètres.';
        loading = false;
      });
    }
  }

  @override
  void dispose() {
    generation++;
    widget.api.sessionVersion.removeListener(sessionChanged);
    super.dispose();
  }

  Future<void> load() async {
    final version = ++generation;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await Future.wait([
        widget.api.fetchSecurity(),
        widget.api.fetchPersonalSessions(),
      ]);
      if (mounted && version == generation) {
        setState(() {
          state = result[0] as AdminSecurityState;
          sessions = result[1] as List<AdminPersonalSession>;
        });
      }
    } catch (e) {
      if (mounted && version == generation) {
        setState(() => error = securityError(e));
      }
    } finally {
      if (mounted && version == generation) setState(() => loading = false);
    }
  }

  Future<void> revoke(AdminPersonalSession session) async {
    if (busy || loading) return;
    final version = generation;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          session.current
              ? 'Fermer cette session ?'
              : 'Révoquer cette session ?',
        ),
        content: Text(
          session.current
              ? 'Tu devras te reconnecter pour continuer.'
              : 'Cette connexion perdra immédiatement son accès.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Révoquer'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || version != generation) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.api.revokePersonalSession(session.id);
      if (!mounted || version != generation) return;
      if (session.current) {
        await widget.api.logout();
      } else {
        await load();
      }
    } catch (e) {
      if (mounted && version == generation) {
        setState(
          () => error =
              '${securityError(e)} Relis la liste avant de recommencer.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> rotate() async {
    final version = generation;
    final challenge = await showDialog<AdminEnrollmentChallenge>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _RotateDialog(api: widget.api),
    );
    if (challenge == null || !mounted || version != generation) return;
    await Navigator.of(context).push(
      MaterialPageRoute<bool>(
        builder: (_) =>
            AdminEnrollmentPage(api: widget.api, challenge: challenge),
      ),
    );
    if (mounted && widget.api.accessToken != null) await load();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 24),
      const Text(
        'Sécurité du compte',
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
      ),
      if (loading || busy) const LinearProgressIndicator(),
      if (error != null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Semantics(
            liveRegion: true,
            child: Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ),
      if (state != null) ...[
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.verified_user_outlined),
          title: Text(
            state!.mfaConfigured
                ? 'Double authentification configurée'
                : 'Double authentification à configurer',
          ),
          subtitle: const Text(
            'Le remplacement exige ton mot de passe et ton MFA actuel. En cas de perte, contacte un autre gestionnaire IAM.',
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(
            onPressed: loading || busy ? null : rotate,
            child: const Text('Remplacer mon MFA'),
          ),
        ),
      ],
      const SizedBox(height: 24),
      const Text(
        'Mes sessions',
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
      ),
      const Text(
        'Connexions actives de ton compte, 100 au maximum. Les dates proviennent du serveur ; aucun appareil ou lieu n’est déduit.',
      ),
      if (!loading && sessions.isEmpty && error == null)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Text(
            'Aucune session active retournée. Actualise ou reconnecte-toi.',
          ),
        ),
      for (final session in sessions)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                session.current ? 'Session actuelle' : 'Autre session',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              Text('Ouverte le ${securityTime(session.createdAt)}'),
              Text(
                'Renouvelée le ${securityTime(session.updatedAt)} · expire le ${securityTime(session.expiresAt)}',
              ),
              TextButton(
                onPressed: loading || busy ? null : () => revoke(session),
                child: Text(
                  session.current
                      ? 'Fermer cette session'
                      : 'Révoquer cette session',
                ),
              ),
              const Divider(),
            ],
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: loading || busy ? null : load,
          icon: const Icon(Icons.refresh),
          label: const Text('Actualiser les sessions'),
        ),
      ),
    ],
  );
}

class _RotateDialog extends StatefulWidget {
  const _RotateDialog({required this.api});
  final AdminApiClient api;
  @override
  State<_RotateDialog> createState() => _RotateDialogState();
}

class _RotateDialogState extends State<_RotateDialog> {
  final form = GlobalKey<FormState>();
  final password = TextEditingController(), totp = TextEditingController();
  bool busy = false;
  String? error;
  @override
  void dispose() {
    password.dispose();
    totp.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy || !form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final challenge = await widget.api.rotateMfa(
        password.text,
        totp.text.trim(),
      );
      if (mounted) Navigator.pop(context, challenge);
    } catch (e) {
      if (mounted) {
        setState(
          () => error =
              '${securityError(e)} Le MFA courant reste valable tant que le remplacement n’est pas confirmé.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: const Text('Vérifier mon identité'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Après une connexion récente, attends le prochain code de ton application avant de continuer.',
                ),
                if (busy) const LinearProgressIndicator(),
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                const SizedBox(height: 16),
                securityInput(
                  password,
                  'Mot de passe actuel',
                  secret: true,
                  enabled: !busy,
                ),
                securityInput(
                  totp,
                  'Code MFA actuel',
                  totp: true,
                  enabled: !busy,
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: busy ? null : submit,
          child: const Text('Continuer'),
        ),
      ],
    ),
  );
}

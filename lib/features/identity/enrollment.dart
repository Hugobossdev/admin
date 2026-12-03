import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/admin_api.dart';
import '../../core/admin_security_api.dart';
import '../../ui/admin_tokens.dart';

String securityError(Object error) => error is AdminApiException
    ? error.message
    : 'Opération non confirmée. Vérifie le réseau puis relis l’état.';
bool uncertainSecurity(Object error) =>
    error is! AdminApiException ||
    error.statusCode == 0 ||
    error.statusCode >= 500 ||
    error.statusCode == 408;
String securityTime(DateTime date) {
  final d = date.toLocal();
  String pad(int n) => '$n'.padLeft(2, '0');
  return '${pad(d.day)}/${pad(d.month)}/${d.year} à ${pad(d.hour)}:${pad(d.minute)}';
}

Widget securityInput(
  TextEditingController controller,
  String label, {
  bool secret = false,
  bool enabled = true,
  int min = 1,
  int max = 128,
  bool totp = false,
  bool email = false,
}) => Padding(
  padding: const EdgeInsets.only(bottom: 16),
  child: TextFormField(
    controller: controller,
    enabled: enabled,
    obscureText: secret,
    autocorrect: false,
    enableSuggestions: false,
    keyboardType: totp
        ? TextInputType.number
        : email
        ? TextInputType.emailAddress
        : TextInputType.text,
    decoration: InputDecoration(labelText: label, errorMaxLines: 3),
    validator: (text) {
      final value = secret ? text ?? '' : (text ?? '').trim();
      if (totp && !RegExp(r'^\d{6}$').hasMatch(value)) {
        return 'Saisis les 6 chiffres affichés dans ton application.';
      }
      if (email && !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value)) {
        return 'Saisis une adresse email valide.';
      }
      return value.length < min || value.length > max
          ? 'Saisis entre $min et $max caractères.'
          : null;
    },
  ),
);

class AdminEnrollmentPage extends StatefulWidget {
  const AdminEnrollmentPage({super.key, required this.api, this.challenge});
  final AdminApiClient api;
  final AdminEnrollmentChallenge? challenge;
  @override
  State<AdminEnrollmentPage> createState() => _AdminEnrollmentPageState();
}

class _AdminEnrollmentPageState extends State<AdminEnrollmentPage> {
  final form = GlobalKey<FormState>();
  final email = TextEditingController(),
      token = TextEditingController(),
      password = TextEditingController(),
      confirmation = TextEditingController(),
      totp = TextEditingController();
  AdminEnrollmentChallenge? challenge;
  Map<String, dynamic>? frozen;
  String? error;
  bool busy = false, lostOpening = false, completed = false, stale = false;
  @override
  void initState() {
    super.initState();
    challenge = widget.challenge;
    widget.api.sessionVersion.addListener(sessionChanged);
  }

  void sessionChanged() {
    if (!mounted || completed) return;
    setState(() {
      stale = true;
      challenge = null;
      frozen = null;
      token.clear();
      password.clear();
      confirmation.clear();
      totp.clear();
    });
  }

  @override
  void dispose() {
    widget.api.sessionVersion.removeListener(sessionChanged);
    for (final c in [email, token, password, confirmation, totp]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> submit() async {
    if (busy ||
        completed ||
        stale ||
        lostOpening ||
        (frozen == null && !form.currentState!.validate())) {
      return;
    }
    if (challenge != null &&
        frozen == null &&
        password.text != confirmation.text) {
      setState(() => error = 'Les deux mots de passe doivent être identiques.');
      return;
    }
    final opening = challenge == null;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (opening) {
        final result = await widget.api.openEnrollment(
          email.text.trim(),
          token.text.trim(),
        );
        if (!mounted || stale) return;
        setState(() {
          challenge = result;
          token.clear();
        });
      } else {
        frozen ??= {
          'token': challenge!.token,
          'password': password.text,
          'totp': totp.text.trim(),
        };
        await widget.api.finishEnrollment(frozen!);
        if (!mounted || stale) return;
        setState(() {
          completed = true;
          challenge = null;
          frozen = null;
          password.clear();
          confirmation.clear();
          totp.clear();
        });
        if (widget.challenge != null) {
          await widget.api.logout();
        }
      }
    } catch (exception) {
      if (mounted && !stale) {
        setState(() {
          if (opening && uncertainSecurity(exception)) lostOpening = true;
          if (!opening && !uncertainSecurity(exception)) frozen = null;
          error = lostOpening
              ? 'L’ouverture n’est pas confirmée. Ce code peut déjà être utilisé : demande un nouveau code au gestionnaire.'
              : securityError(exception);
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked = busy || frozen != null || stale || lostOpening;
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('Activer mon accès')),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Form(
                  key: form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (busy) const LinearProgressIndicator(),
                      if (stale)
                        const Text(
                          'La session a changé. Ferme cet écran et recommence.',
                        ),
                      if (error != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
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
                      if (completed) ...[
                        const Icon(
                          Icons.check_circle_outline,
                          size: 40,
                          color: AdminColors.success,
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Accès configuré',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const Text(
                          'Connecte-toi avec ton nouveau mot de passe et un code de ton application d’authentification. Les anciennes sessions ont été révoquées.',
                        ),
                        const SizedBox(height: 24),
                        FilledButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('Retour à la connexion'),
                        ),
                      ] else if (challenge == null) ...[
                        const Text(
                          'Ouvrir mon invitation',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Utilise le code remis personnellement par ton gestionnaire. Il expire après 24 heures et ne sert qu’une fois.',
                        ),
                        const SizedBox(height: 24),
                        securityInput(
                          email,
                          'Email du membre',
                          email: true,
                          max: 254,
                          enabled: !locked,
                        ),
                        securityInput(
                          token,
                          'Code de remise',
                          secret: true,
                          max: 101,
                          min: 101,
                          enabled: !locked,
                        ),
                        FilledButton(
                          onPressed: locked ? null : submit,
                          child: const Text('Ouvrir le code'),
                        ),
                      ] else ...[
                        const Text(
                          'Configurer le second facteur',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text('Compte : ${challenge!.email}'),
                        Text(
                          'À terminer avant le ${securityTime(challenge!.expiresAt)}.',
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Ajoute un compte dans ton application d’authentification : clé manuelle, codes à 6 chiffres, renouvelés toutes les 30 secondes.',
                        ),
                        const SizedBox(height: 12),
                        const Text('Clé privée de configuration'),
                        SelectableText(
                          challenge!.secret,
                          style: const TextStyle(
                            fontSize: 18,
                            letterSpacing: 1,
                          ),
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: locked
                                ? null
                                : () => Clipboard.setData(
                                    ClipboardData(text: challenge!.secret),
                                  ),
                            icon: const Icon(Icons.copy),
                            label: const Text('Copier la clé'),
                          ),
                        ),
                        const SizedBox(height: 16),
                        securityInput(
                          password,
                          'Nouveau mot de passe',
                          secret: true,
                          min: 12,
                          enabled: !locked,
                        ),
                        securityInput(
                          confirmation,
                          'Confirmer le mot de passe',
                          secret: true,
                          min: 12,
                          enabled: !locked,
                        ),
                        securityInput(
                          totp,
                          'Code du nouveau MFA',
                          totp: true,
                          enabled: !locked,
                        ),
                        const Text(
                          'Cinq essais au maximum. La clé reste privée et n’est pas conservée dans ce navigateur après fermeture.',
                        ),
                        if (frozen != null)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Text(
                              'Confirmation incertaine : vérifie la même demande ou essaie de te connecter.',
                            ),
                          ),
                        const SizedBox(height: 20),
                        FilledButton(
                          onPressed: busy || stale ? null : submit,
                          child: Text(
                            frozen == null
                                ? 'Valider mon accès'
                                : 'Vérifier la validation',
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

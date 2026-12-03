import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../ui/admin_tokens.dart';

/// Paramètres de l'établissement. Chaque valeur vient du Core API ; rien n'est conservé localement.
class BusinessSettingsPanel extends StatefulWidget {
  const BusinessSettingsPanel({
    super.key,
    required this.api,
    this.onOpenKitchens,
  });
  final AdminApiClient api;
  final VoidCallback? onOpenKitchens;
  @override
  State<BusinessSettingsPanel> createState() => _BusinessSettingsPanelState();
}

class _BusinessSettingsPanelState extends State<BusinessSettingsPanel> {
  static const textFields = {
    'name': 'Nom commercial',
    'legalName': 'Raison sociale',
    'description': 'Présentation',
    'phone': 'Téléphone international (+…)',
    'email': 'Email de contact',
    'address': 'Adresse',
    'city': 'Ville',
    'country': 'Pays',
    'website': 'Site web (https://…)',
  };
  final form = GlobalKey<FormState>();
  final inputs = {
    for (final key in textFields.keys) key: TextEditingController(),
  };
  final low = TextEditingController(),
      stale = TextEditingController(),
      reason = TextEditingController();
  bool autoDisable = false, loading = true, saving = false;
  int version = 0;
  String? error, updatedBy, updatedAt, mutationKey;
  Map<String, dynamic> effective = const {};

  bool get canWrite => widget.api.allows('settings.write');

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    for (final c in [...inputs.values, low, stale, reason]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final data = await widget.api.get('/admin/settings', authenticated: true);
      if (data is! Map<String, dynamic> ||
          data['settings'] is! Map<String, dynamic>) {
        throw const FormatException();
      }
      final row = data['settings'] as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        for (final key in textFields.keys) {
          inputs[key]!.text = '${row[key] ?? ''}';
        }
        low.text = '${row['lowStockThreshold']}';
        stale.text = '${row['stockStaleDays']}';
        autoDisable = row['autoDisableOnStockOut'] == true;
        version = row['version'] is int ? row['version'] as int : 0;
        updatedBy = data['updatedBy'] as String?;
        updatedAt = row['updatedAt'] as String?;
        effective = data['effective'] is Map<String, dynamic>
            ? data['effective'] as Map<String, dynamic>
            : const {};
      });
    } on AdminApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'Paramètres illisibles.');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    mutationKey ??= widget.api.newMutationKey();
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.api.put(
        '/admin/settings',
        body: {
          'expectedVersion': version,
          'reason': reason.text.trim(),
          for (final key in textFields.keys) key: inputs[key]!.text.trim(),
          'lowStockThreshold': int.parse(low.text.trim()),
          'stockStaleDays': int.parse(stale.text.trim()),
          'autoDisableOnStockOut': autoDisable,
        },
        authenticated: true,
        idempotencyKey: mutationKey,
      );
      mutationKey = null;
      reason.clear();
      await load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Paramètres enregistrés sur le serveur.'),
          ),
        );
      }
    } on AdminApiException catch (e) {
      // Une réponse du serveur est définitive ; seule une coupure réseau garde la clé de reprise.
      mutationKey = null;
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Réponse non reçue. Réessayez : l’envoi ne sera pas appliqué deux fois.',
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Widget section(String title, String? subtitle, List<Widget> children) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: const TextStyle(fontSize: 12, color: AdminColors.muted),
            ),
          ],
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    ),
  );

  Widget text(String key) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: inputs[key],
      enabled: canWrite,
      maxLines: key == 'description' ? 3 : 1,
      decoration: InputDecoration(labelText: textFields[key]),
      validator: (value) {
        final v = value?.trim() ?? '';
        if (v.isEmpty) return null;
        if (key == 'phone' && !RegExp(r'^\+[1-9]\d{7,14}$').hasMatch(v)) {
          return 'Format attendu : +22990000000';
        }
        if (key == 'email' && !v.contains('@')) return 'Email invalide.';
        if (key == 'website' && !RegExp(r'^https?://\S+$').hasMatch(v)) {
          return 'Adresse http(s) attendue.';
        }
        return null;
      },
    ),
  );

  Widget number(
    TextEditingController c,
    String label,
    String helper,
    int min,
    int max,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: c,
      enabled: canWrite,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(
        labelText: label,
        helperText: helper,
        helperMaxLines: 2,
      ),
      validator: (value) {
        final v = int.tryParse(value?.trim() ?? '');
        return v == null || v < min || v > max
            ? 'Entier de $min à $max attendu.'
            : null;
      },
    ),
  );

  Widget fact(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(label, style: const TextStyle(color: AdminColors.muted)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Padding(
        padding: EdgeInsets.all(40),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (error != null && effective.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Text(error!, style: const TextStyle(color: AdminColors.error)),
            TextButton(onPressed: load, child: const Text('Réessayer')),
          ],
        ),
      );
    }
    final kitchens = effective['kitchens'] is List
        ? (effective['kitchens'] as List)
              .whereType<Map<String, dynamic>>()
              .toList()
        : const <Map<String, dynamic>>[];
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Form(
        key: form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!canWrite)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text(
                  'Lecture seule : votre profil ne permet pas de modifier ces paramètres.',
                ),
              ),
            section(
              'Établissement et coordonnées',
              'Référence interne : pas encore diffusée aux applications clientes.',
              [for (final key in textFields.keys) text(key)],
            ),
            const SizedBox(height: 14),
            section(
              'Catalogue et stocks',
              'Ces règles s’appliquent immédiatement côté serveur.',
              [
                number(
                  low,
                  'Seuil de stock faible (portions libres)',
                  'Un seuil défini sur un produit reste prioritaire.',
                  0,
                  100000,
                ),
                number(
                  stale,
                  'Comptage obsolète après (jours)',
                  'Au-delà, le produit est signalé à recompter.',
                  1,
                  365,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: autoDisable,
                  onChanged: canWrite
                      ? (v) => setState(() => autoDisable = v)
                      : null,
                  title: const Text(
                    'Couper automatiquement un article en rupture',
                  ),
                  subtitle: const Text(
                    'Appliqué lors d’un comptage ou d’un ajustement. L’article revient seul au réapprovisionnement, sauf s’il a été coupé à la main.',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            section(
              'Commandes, taxes et frais',
              'Valeurs appliquées par le serveur : consultation seule.',
              [
                fact('Devise', 'Franc CFA (${effective['currency'] ?? 'XOF'})'),
                fact(
                  'Frais de service',
                  '${effective['serviceFee'] ?? 0} FCFA',
                ),
                fact(
                  'Taxes',
                  effective['taxApplied'] == true
                      ? 'Appliquées'
                      : 'Aucune taxe appliquée au prix',
                ),
                fact(
                  'Validité d’un devis',
                  '${effective['quoteValidityMinutes'] ?? '—'} min',
                ),
                fact(
                  'Délai de paiement',
                  '${effective['paymentWindowMinutes'] ?? '—'} min',
                ),
                fact(
                  'Commandes impayées par client',
                  '${effective['maxUnpaidOrdersPerCustomer'] ?? '—'} au maximum',
                ),
              ],
            ),
            const SizedBox(height: 14),
            section(
              'Horaires et livraison',
              'Définis cuisine par cuisine : modifiez-les dans le module Cuisines.',
              [
                if (kitchens.isEmpty) const Text('Aucune cuisine visible.'),
                for (final kitchen in kitchens) ...[
                  fact(
                    '${kitchen['name']}${kitchen['active'] == true ? '' : ' (inactive)'}',
                    '${kitchen['schedules'] is List ? (kitchen['schedules'] as List).length : 0} créneau(x) · ${kitchen['zones'] is List ? (kitchen['zones'] as List).length : 0} zone(s)',
                  ),
                ],
                if (widget.onOpenKitchens != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: widget.onOpenKitchens,
                      child: const Text('Ouvrir les cuisines'),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            if (canWrite)
              section(
                'Enregistrer',
                updatedAt == null
                    ? 'Aucun enregistrement : valeurs par défaut du serveur.'
                    : 'Dernière modification : ${updatedAt!.substring(0, 16).replaceFirst('T', ' ')} UTC${updatedBy == null ? '' : ' par $updatedBy'}.',
                [
                  TextFormField(
                    controller: reason,
                    decoration: const InputDecoration(
                      labelText: 'Motif (journal d’audit)',
                    ),
                    validator: (v) => (v?.trim().length ?? 0) < 3
                        ? 'Motif obligatoire (3 caractères minimum).'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(
                        error!,
                        style: const TextStyle(color: AdminColors.error),
                      ),
                    ),
                  FilledButton(
                    onPressed: saving ? null : save,
                    child: Text(saving ? 'Enregistrement…' : 'Enregistrer'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

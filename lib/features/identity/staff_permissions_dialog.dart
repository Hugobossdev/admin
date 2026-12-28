import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../ui/admin_tokens.dart';
import '../shell/operation_records.dart';

/// Domaine d'un droit (le préfixe de son code), dans les mots de l'équipe.
const _groups = {
  'kitchens': 'Cuisines',
  'dashboard': 'Tableau de bord',
  'orders': 'Commandes',
  'production': 'Production',
  'cake': 'Gâteaux sur mesure',
  'catalog': 'Catalogue',
  'allergens': 'Allergènes',
  'inventory': 'Stock',
  'purchases': 'Achats',
  'dispatch': 'Livraisons',
  'drivers': 'Livreurs',
  'finance': 'Finance',
  'marketing': 'Marketing',
  'customers': 'Clients',
  'loyalty': 'Fidélité',
  'support': 'Assistance',
  'privacy': 'Données personnelles',
  'reports': 'Rapports',
  'audit': 'Audit',
  'iam': 'Accès',
  'settings': 'Réglages',
  'system': 'Système',
};

/// Libellé de chaque droit du serveur ; un code inconnu s'affiche tel quel.
const _labels = {
  'kitchens.read': 'Voir les cuisines',
  'kitchens.write': 'Modifier les cuisines',
  'dashboard.read': 'Voir le tableau de bord',
  'orders.read': 'Voir les commandes',
  'orders.cancel': 'Annuler une commande',
  'orders.accept': 'Confirmer ou refuser une commande',
  'orders.cancel_dispatched': 'Annuler après affectation d’un livreur',
  'orders.incidents': 'Traiter les incidents de commande',
  'production.read': 'Voir la production',
  'production.write': 'Agir sur la production',
  'cake.read': 'Voir les demandes de gâteaux',
  'cake.write': 'Traiter les demandes de gâteaux',
  'catalog.read': 'Voir le catalogue',
  'catalog.write': 'Modifier le catalogue',
  'catalog.availability': 'Mettre en rupture ou remettre en vente',
  'allergens.verify': 'Valider les allergènes',
  'inventory.read': 'Voir le stock',
  'inventory.write': 'Modifier le stock',
  'inventory.validate': 'Valider un inventaire',
  'purchases.read': 'Voir les achats',
  'purchases.write': 'Passer et modifier les achats',
  'dispatch.read': 'Voir les livraisons',
  'dispatch.write': 'Affecter les livreurs, gérer retours et preuves',
  'drivers.read': 'Voir les livreurs',
  'drivers.write': 'Gérer les livreurs et leurs pièces',
  'finance.read': 'Voir la finance',
  'finance.refund': 'Rembourser',
  'finance.payout': 'Valider les versements',
  'marketing.read': 'Voir le marketing',
  'marketing.write': 'Gérer coupons, campagnes et envois groupés',
  'customers.read': 'Voir les clients',
  'customers.pii': 'Voir les coordonnées des clients',
  'customers.write': 'Modifier les clients',
  'customers.restrict': 'Restreindre un client',
  'loyalty.read': 'Voir la fidélité',
  'loyalty.adjust': 'Ajuster les points de fidélité',
  'support.read': 'Voir l’assistance et les avis',
  'support.write': 'Répondre à l’assistance, modérer les avis',
  'privacy.prepare': 'Préparer une suppression de compte',
  'reports.read': 'Voir les rapports',
  'reports.export': 'Exporter les rapports',
  'audit.read': 'Voir le journal d’audit et les analyses',
  'iam.manage': 'Gérer les accès de l’équipe',
  'settings.read': 'Voir les réglages',
  'settings.write': 'Modifier les réglages',
  'system.read': 'Voir l’état du système',
  'system.write': 'Agir sur le système',
};

/// Droit que le serveur exige en plus : coché seul, celui de gauche ne sert à rien.
const _requires = {
  'customers.pii': 'customers.read',
  'customers.write': 'customers.read',
  'customers.restrict': 'customers.read',
  'loyalty.adjust': 'customers.read',
  'orders.cancel_dispatched': 'orders.cancel',
  'reports.export': 'reports.read',
};

/// Pourquoi un droit ne se coche ni ne se décoche (décidé par le serveur).
const _locks = {
  'access': 'Réservé au super administrateur',
  'staff': 'Indisponible pour le personnel de cuisine',
  'always': 'Accordé à toute l’équipe',
};

typedef _Right = ({
  String code,
  bool fromProfile,
  bool effective,
  String? lock,
});

/// Droits d'un membre : ceux de son profil, plus ou moins ses ajustements.
/// Rend `true` quand un changement a été enregistré.
class StaffPermissionsDialog extends StatefulWidget {
  const StaffPermissionsDialog({
    super.key,
    required this.api,
    required this.memberId,
    required this.name,
  });
  final AdminApiClient api;
  final String memberId, name;
  @override
  State<StaffPermissionsDialog> createState() => _StaffPermissionsDialogState();
}

class _StaffPermissionsDialogState extends State<StaffPermissionsDialog> {
  final reason = TextEditingController();
  final wanted = <String, bool>{};
  List<_Right> rights = const [];
  String profile = '', role = '';
  String? error;
  bool loading = true, busy = false, adjustable = false;

  String get path => '/admin/staff/${widget.memberId}/permissions';

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final data = await widget.api.get(
        path,
        authenticated: true,
      ) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        rights = [
          for (final raw in data['items'] as List)
            (
              code: '${raw['permission']}',
              fromProfile: raw['fromProfile'] == true,
              effective: raw['effective'] == true,
              lock: raw['locked'] as String?,
            ),
        ];
        wanted
          ..clear()
          ..addEntries(rights.map((r) => MapEntry(r.code, r.effective)));
        profile = '${data['adminProfile'] ?? ''}';
        role = '${data['role'] ?? ''}';
        adjustable = data['adjustable'] == true;
        loading = false;
      });
    } catch (exception) {
      if (!mounted) return;
      setState(() {
        loading = false;
        error =
            exception is AdminApiException &&
                exception.statusCode == 404 &&
                exception.message != 'Membre introuvable.'
            ? 'Le serveur ne propose pas encore les droits par membre.'
            : exception is AdminApiException
            ? exception.message
            : 'Chargement impossible. Vérifie le réseau puis rouvre la fenêtre.';
      });
    }
  }

  bool editable(_Right right) => adjustable && !busy && right.lock == null;
  bool get dirty => rights.any((r) => wanted[r.code] != r.effective);
  bool get adjusted =>
      rights.any((r) => r.lock == null && wanted[r.code] != r.fromProfile);

  Future<void> save() async {
    final free = rights.where((r) => r.lock == null);
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.api.post(
        path,
        authenticated: true,
        body: {
          'granted': [
            for (final r in free)
              if (wanted[r.code]! && !r.fromProfile) r.code,
          ],
          'revoked': [
            for (final r in free)
              if (!wanted[r.code]! && r.fromProfile) r.code,
          ],
          'reason': reason.text.trim(),
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (exception) {
      if (!mounted) return;
      setState(() {
        busy = false;
        error = exception is AdminApiException
            ? exception.message
            : 'Enregistrement impossible. Vérifie le réseau puis réessaie.';
      });
    }
  }

  Widget tile(_Right right) {
    final value = wanted[right.code] ?? false;
    final change = right.lock != null
        ? _locks[right.lock] ?? 'Non modifiable'
        : value == right.fromProfile
        ? null
        : value
        ? 'Ajouté'
        : 'Retiré';
    final needs = _requires[right.code];
    final alone =
        right.lock == null && value && needs != null && wanted[needs] != true
        ? 'ans effet sans « ${_labels[needs] ?? needs} »'
        : null;
    final note = alone == null
        ? change
        : change == null
        ? 'S$alone'
        : '$change · s$alone';
    return CheckboxListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      value: value,
      onChanged: editable(right)
          ? (next) => setState(() => wanted[right.code] = next ?? false)
          : null,
      title: Text(_labels[right.code] ?? right.code),
      subtitle: note == null
          ? null
          : Text(
              note,
              style: TextStyle(
                fontWeight: right.lock == null ? FontWeight.w700 : null,
                color: right.lock != null
                    ? AdminColors.muted
                    : value
                    ? AdminColors.action
                    : AdminColors.errorText,
              ),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<_Right>>{};
    for (final right in rights) {
      (groups[right.code.split('.').first] ??= []).add(right);
    }
    final canSave =
        adjustable && !busy && dirty && reason.text.trim().length >= 3;
    return AlertDialog(
      scrollable: true,
      title: Text('Droits de ${widget.name}'),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (loading) const Center(child: CircularProgressIndicator()),
            if (rights.isNotEmpty) ...[
              Text(
                'Profil ${technicalLabel(profile)} · ${technicalLabel(role)}',
                style: const TextStyle(color: AdminColors.muted),
              ),
              if (!adjustable)
                const Padding(
                  padding: EdgeInsets.only(top: AdminSpace.s),
                  child: Text(
                    'Les droits de ce profil ne sont pas ajustables.',
                  ),
                ),
              for (final entry in groups.entries) ...[
                Padding(
                  padding: const EdgeInsets.only(top: AdminSpace.l),
                  child: Semantics(
                    header: true,
                    child: Text(
                      _groups[entry.key] ?? 'Autres',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                ),
                for (final right in entry.value) tile(right),
              ],
              if (adjustable)
                const Padding(
                  padding: EdgeInsets.only(top: AdminSpace.l),
                  child: Text(
                    'Le serveur applique le changement tout de suite ; le membre le verra dans ses menus à sa prochaine connexion. Une invitation en attente devra être renvoyée.',
                    style: TextStyle(color: AdminColors.muted),
                  ),
                ),
              if (adjustable)
                Padding(
                  padding: const EdgeInsets.only(top: AdminSpace.l),
                  child: TextField(
                    controller: reason,
                    enabled: !busy,
                    maxLength: 500,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Motif (journalisé, 3 caractères au moins)',
                    ),
                  ),
                ),
            ],
            if (error != null)
              Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsets.only(top: AdminSpace.s),
                  child: Text(
                    error!,
                    style: const TextStyle(color: AdminColors.errorText),
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Fermer'),
        ),
        if (adjustable) ...[
          OutlinedButton(
            onPressed: busy || !adjusted
                ? null
                : () => setState(() {
                    for (final r in rights) {
                      if (r.lock == null) wanted[r.code] = r.fromProfile;
                    }
                  }),
            child: const Text('Revenir au profil'),
          ),
          FilledButton(
            onPressed: canSave ? save : null,
            child: const Text('Enregistrer'),
          ),
        ],
      ],
    );
  }
}

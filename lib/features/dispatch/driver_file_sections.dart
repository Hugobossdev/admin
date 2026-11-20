import 'package:flutter/material.dart';

import '../../core/money.dart';
import '../../core/private_download.dart';

const _decisionLabels = {
  'driver.approved': 'Dossier validé',
  'driver.rejected': 'Dossier refusé',
  'driver.suspended': 'Livreur suspendu',
  'driver.reactivated': 'Livreur réactivé',
  'driver.submitted': 'Dossier envoyé',
  'driver.profile_updated': 'Profil modifié',
  'driver.vehicle_updated': 'Véhicule modifié',
  'driver.documents_updated': 'Justificatifs modifiés',
  'driver.availability_changed': 'Disponibilité modifiée',
  'driver.tracking_consent': 'Consentement à la localisation modifié',
};

/// Sections de la fiche livreur : chacune disparaît quand sa donnée est absente
/// (droit manquant côté serveur ou réponse incomplète).
List<Widget> driverFileSections(
  BuildContext context,
  Map<String, dynamic> data, {
  required void Function(Object error) onError,
}) {
  Map<String, dynamic>? map(String key) =>
      data[key] is Map ? Map<String, dynamic>.from(data[key] as Map) : null;
  final contact = map('contact'),
      balance = map('balance'),
      stats = map('stats');
  final decisions = (data['decisions'] as List? ?? const []).whereType<Map>();
  Widget heading(String title) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 10),
    child: Text(title, style: Theme.of(context).textTheme.titleMedium),
  );
  Widget line(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: SelectableText(text),
  );
  Widget link(String label, String? value, String scheme) =>
      value == null || value.isEmpty
      ? line('$label : Non renseigné')
      : Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text('$label :'),
            TextButton(
              onPressed: () {
                try {
                  openPrivateDownload('$scheme:$value');
                } catch (e) {
                  onError(e);
                }
              },
              child: Text(value),
            ),
          ],
        );
  final offers = stats?['offers'] is Map
      ? Map<String, dynamic>.from(stats!['offers'] as Map)
      : const <String, dynamic>{};
  return [
    if (contact != null) ...[
      heading('Contact'),
      link('Téléphone', contact['phone'] as String?, 'tel'),
      link('E-mail', contact['email'] as String?, 'mailto'),
    ],
    if (balance != null) ...[
      heading('Soldes'),
      line('Gains : ${formatXof(balance['earned'] as num? ?? 0)}'),
      line('Déjà payé : ${formatXof(balance['paid'] as num? ?? 0)}'),
      line('Reste dû : ${formatXof(balance['due'] as num? ?? 0)}'),
      line(
        'Disponible au retrait : ${formatXof(balance['available'] as num? ?? 0)}',
      ),
      line(
        'Espèces à remettre : ${formatXof(balance['cashOwed'] as num? ?? 0)}',
      ),
    ],
    if (stats != null) ...[
      heading('Activité'),
      line('Livraisons réussies : ${stats['delivered']}'),
      line('Livraisons en échec : ${stats['failed']}'),
      line('Offres acceptées : ${offers['accepted'] ?? 0}'),
      line('Offres refusées : ${offers['rejected'] ?? 0}'),
      line('Offres expirées : ${offers['expired'] ?? 0}'),
      line('Incidents signalés : ${stats['incidents']}'),
    ],
    if (data['decisions'] is List) ...[
      heading('Historique des décisions'),
      if (decisions.isEmpty) const Text('Aucune décision enregistrée.'),
      for (final d in decisions)
        line(
          '${DateTime.tryParse('${d['createdAt']}')?.toLocal().toString().split('.').first ?? ''} · '
          '${_decisionLabels['${d['action']}'] ?? '${d['action']}'} · par ${d['author']}'
          '${d['reason'] == null ? '' : ' · Motif : ${d['reason']}'}',
        ),
    ],
  ];
}

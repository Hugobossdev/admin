import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../core/private_document_link.dart';
import '../../core/open_document.dart';

class DriverDocuments extends StatefulWidget {
  const DriverDocuments({
    super.key,
    required this.api,
    required this.driverId,
    required this.documents,
    this.open = openPrivateDocument,
  });
  final AdminApiClient api;
  final String driverId;
  final List<dynamic> documents;
  final void Function(Uri) open;
  @override
  State<DriverDocuments> createState() => _DriverDocumentsState();
}

class _DriverDocumentsState extends State<DriverDocuments>
    with WidgetsBindingObserver {
  final links = <String, PrivateDocumentLink>{};
  final errors = <String, String>{};
  final busy = <String>{};
  int generation = 0;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.api.sessionVersion.addListener(clear);
    widget.api.kitchenScope.addListener(clear);
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (links.values.any((link) => link.expired)) {
        setState(() => links.removeWhere((_, link) => link.expired));
      }
    });
  }

  void clear() {
    generation++;
    if (mounted) {
      setState(() {
        links.clear();
        errors.clear();
        busy.clear();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) clear();
  }

  @override
  void dispose() {
    generation++;
    timer?.cancel();
    widget.api.sessionVersion.removeListener(clear);
    widget.api.kitchenScope.removeListener(clear);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> prepare(String id) async {
    final version = generation;
    setState(() {
      busy.add(id);
      errors.remove(id);
      links.remove(id);
    });
    try {
      final link = await widget.api.driverDocument(widget.driverId, id);
      if (!mounted || version != generation) return;
      if (link.expired) {
        errors[id] = 'Lien expiré. Demande un nouveau lien.';
      } else {
        links[id] = link;
      }
    } catch (e) {
      if (!mounted || version != generation) return;
      errors[id] = e is AdminApiException
          ? e.message
          : 'Justificatif indisponible. Réessaie.';
    } finally {
      if (mounted && version == generation) setState(() => busy.remove(id));
    }
  }

  void open(String id) {
    final link = links[id];
    if (link == null ||
        link.expired ||
        widget.api.accessToken == null ||
        !widget.api.allows('drivers.write')) {
      clear();
      return;
    }
    try {
      widget.open(link.uri);
    } catch (_) {
      setState(
        () => errors[id] = 'Ouverture impossible dans ce navigateur. Réessaie.',
      );
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'Justificatifs privés',
        style: TextStyle(fontWeight: FontWeight.bold),
      ),
      const Text(
        'Prépare un accès temporaire, puis ouvre le justificatif. Le lien expire au plus tard après 2 minutes. Si le téléchargement échoue, demande un nouveau lien.',
      ),
      if (!widget.api.allows('drivers.write'))
        const Text('Permission de vérification des dossiers requise.'),
      if (widget.documents.isEmpty)
        const Text('Aucun justificatif dans ce dossier.'),
      for (final document in widget.documents)
        if (document is Map && document['fileId'] is String)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  const {
                        'IDENTITY': 'Pièce d’identité',
                        'LICENSE': 'Permis de conduire',
                        'VEHICLE': 'Document du véhicule',
                      }[document['kind']] ??
                      'Justificatif',
                ),
                if (errors[document['fileId']] != null)
                  Text(errors[document['fileId']]!),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed:
                          busy.contains(document['fileId']) ||
                              !widget.api.allows('drivers.write')
                          ? null
                          : () => prepare(document['fileId']),
                      child: Text(
                        busy.contains(document['fileId'])
                            ? 'Chargement…'
                            : 'Préparer un accès privé',
                      ),
                    ),
                    if (links.containsKey(document['fileId']))
                      FilledButton(
                        onPressed: () => open(document['fileId']),
                        child: const Text('Ouvrir le justificatif'),
                      ),
                  ],
                ),
              ],
            ),
          ),
    ],
  );
}

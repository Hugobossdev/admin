import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../core/private_document_link.dart';
import '../../core/open_document.dart';

class CakeReferenceImages extends StatefulWidget {
  const CakeReferenceImages({
    super.key,
    required this.api,
    required this.quoteId,
    required this.images,
  });
  final AdminApiClient api;
  final String quoteId;
  final List<dynamic> images;
  @override
  State<CakeReferenceImages> createState() => _CakeReferenceImagesState();
}

class _CakeReferenceImagesState extends State<CakeReferenceImages> {
  String? busy, error;
  final links = <String, PrivateDocumentLink>{};
  int generation = 0;
  @override
  void initState() {
    super.initState();
    widget.api.sessionVersion.addListener(clear);
    widget.api.kitchenScope.addListener(clear);
  }

  void clear() {
    generation++;
    if (mounted) {
      setState(() {
        links.clear();
        busy = null;
        error = null;
      });
    }
  }

  @override
  void dispose() {
    generation++;
    widget.api.sessionVersion.removeListener(clear);
    widget.api.kitchenScope.removeListener(clear);
    super.dispose();
  }

  Future<void> prepare(String id) async {
    if (busy != null) return;
    final epoch = generation;
    setState(() {
      busy = id;
      error = null;
    });
    try {
      final start = DateTime.now();
      final data = await widget.api.get(
        '/admin/cake-quotes/${widget.quoteId}/images/$id/download-url',
        authenticated: true,
      );
      if (mounted && generation == epoch) {
        setState(() => links[id] = parsePrivateDocumentLink(data, start));
      }
    } catch (_) {
      if (mounted && generation == epoch) {
        setState(() => error = 'Image privée indisponible. Réessaie.');
      }
    } finally {
      if (mounted && generation == epoch) setState(() => busy = null);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final image in widget.images)
        TextButton(
          onPressed: busy != null
              ? null
              : () {
                  final id = image['fileId'] as String;
                  final link = links[id];
                  if (link == null || link.expired) {
                    prepare(id);
                  } else {
                    openPrivateDocument(link.uri);
                  }
                },
          child: Text(
            links[image['fileId']] != null && !links[image['fileId']]!.expired
                ? 'Ouvrir l’image privée'
                : 'Préparer l’accès à l’image',
          ),
        ),
      if (error != null) Text(error!),
    ],
  );
}

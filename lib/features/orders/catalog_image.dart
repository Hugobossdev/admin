import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../ui/admin_tokens.dart';

/// Taille maximale acceptée par le Core API (`CatalogUploadDto`).
const catalogImageMaxBytes = 5242880;

/// Photo choisie localement, avant envoi.
class PickedCatalogImage {
  const PickedCatalogImage({
    required this.name,
    required this.bytes,
    required this.mimeType,
  });
  final String name;
  final Uint8List bytes;
  final String mimeType;
}

/// Type MIME accepté déduit de l'extension, ou null.
String? catalogImageMime(String fileName) {
  final ext = fileName.split('.').last.toLowerCase();
  return switch (ext) {
    'jpg' || 'jpeg' => 'image/jpeg',
    'png' => 'image/png',
    _ => null,
  };
}

/// Sélecteur remplaçable dans les tests.
typedef CatalogImagePicker = Future<PickedCatalogImage?> Function();

Future<PickedCatalogImage?> pickCatalogImage() async {
  final result = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['jpg', 'jpeg', 'png'],
    withData: true,
  );
  final file = result?.files.singleOrNull;
  final bytes = file?.bytes;
  if (file == null || bytes == null) return null;
  final mime = catalogImageMime(file.name);
  if (mime == null) {
    throw const FormatException('Format accepté : JPEG ou PNG.');
  }
  return PickedCatalogImage(name: file.name, bytes: bytes, mimeType: mime);
}

/// Envoie une photo catalogue : URL signée, dépôt direct, puis vérification
/// serveur. Renvoie l'adresse publique à enregistrer dans `imageUrl`.
Future<String> uploadCatalogImage(
  AdminApiClient api, {
  required String kitchenId,
  required PickedCatalogImage image,
}) async {
  if (image.bytes.isEmpty || image.bytes.length > catalogImageMaxBytes) {
    throw const AdminApiException(
      400,
      'IMAGE_SIZE',
      'Photo de 5 Mo au maximum requise.',
    );
  }
  final slot = await api.post(
    '/admin/catalog/images/upload-url',
    body: {
      'kitchenId': kitchenId,
      'mimeType': image.mimeType,
      'size': image.bytes.length,
    },
    authenticated: true,
  );
  if (slot is! Map ||
      slot['fileId'] is! String ||
      slot['uploadUrl'] is! String) {
    throw const AdminApiException(
      502,
      'UPLOAD_SLOT',
      'Réponse d’envoi illisible.',
    );
  }
  final headers = <String, String>{
    'Content-Type': image.mimeType,
    if (slot['headers'] is Map)
      for (final e in (slot['headers'] as Map).entries)
        '${e.key}': '${e.value}',
  };
  final put = await api.httpClient
      .put(
        Uri.parse(slot['uploadUrl'] as String),
        headers: headers,
        body: image.bytes,
      )
      .timeout(
        const Duration(seconds: 60),
        onTimeout: () => throw const AdminApiException(
          408,
          'UPLOAD_TIMEOUT',
          'Envoi de la photo trop long. Réessayez.',
        ),
      );
  if (put.statusCode < 200 || put.statusCode >= 300) {
    throw AdminApiException(
      put.statusCode,
      'UPLOAD_FAILED',
      'Dépôt de la photo refusé par le stockage.',
    );
  }
  final done = await api.post(
    '/admin/catalog/images/${slot['fileId']}/complete',
    authenticated: true,
  );
  if (done is! Map || done['imageUrl'] is! String) {
    throw const AdminApiException(
      502,
      'UPLOAD_COMPLETE',
      'Vérification de la photo illisible.',
    );
  }
  return done['imageUrl'] as String;
}

final _catalogImageId = RegExp(
  r'/api/v1/public/catalog/images/([0-9a-fA-F-]{36})$',
);

/// Identifiant d'une photo hébergée par le Core API, sinon null.
String? catalogImageId(String url) =>
    _catalogImageId.firstMatch(Uri.tryParse(url)?.path ?? '')?.group(1);

final _previews =
    <String, ({int session, DateTime until, Future<String> url})>{};

/// Adresse affichable dans Admin : les photos du Core API passent par un lien
/// signé court (brouillons compris) ; les adresses externes sont gardées.
/// Une seule demande par photo et par session, partagée par les miniatures.
Future<String> catalogImageDisplayUrl(AdminApiClient api, String url) {
  final id = catalogImageId(url);
  if (id == null) return Future.value(url);
  final session = api.sessionVersion.value;
  final cached = _previews[id];
  if (cached != null &&
      cached.session == session &&
      cached.until.isAfter(DateTime.now())) {
    return cached.url;
  }
  final future = api
      .get('/admin/catalog/images/$id/preview', authenticated: true)
      .then((payload) {
        if (payload is! Map || payload['url'] is! String) {
          throw const FormatException('Aperçu illisible.');
        }
        return payload['url'] as String;
      });
  // Liens signés de 300 s : réutilisés 4 minutes au plus ; échec non conservé.
  _previews[id] = (
    session: session,
    until: DateTime.now().add(const Duration(minutes: 4)),
    url: future,
  );
  future.catchError((Object _) {
    if (identical(_previews[id]?.url, future)) _previews.remove(id);
    return '';
  });
  return future;
}

/// Photo catalogue (miniature ou aperçu) avec repli en icône.
class CatalogImage extends StatefulWidget {
  const CatalogImage({
    super.key,
    required this.api,
    required this.url,
    this.size,
    this.height,
    this.fit = BoxFit.cover,
    this.fallback,
  });
  final AdminApiClient api;
  final String url;
  final double? size, height;
  final BoxFit fit;
  final Widget? fallback;
  @override
  State<CatalogImage> createState() => _CatalogImageState();
}

class _CatalogImageState extends State<CatalogImage> {
  late Future<String> display;

  @override
  void initState() {
    super.initState();
    display = catalogImageDisplayUrl(widget.api, widget.url);
  }

  @override
  void didUpdateWidget(CatalogImage old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) {
      display = catalogImageDisplayUrl(widget.api, widget.url);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fallback =
        widget.fallback ??
        const Icon(Icons.broken_image_outlined, color: AdminColors.subtle);
    return SizedBox(
      width: widget.size ?? double.infinity,
      height: widget.height ?? widget.size,
      child: FutureBuilder<String>(
        future: display,
        builder: (context, snapshot) {
          if (snapshot.hasError) return Center(child: fallback);
          final url = snapshot.data;
          if (url == null) {
            return const Center(
              child: SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            );
          }
          return Image.network(
            url,
            fit: widget.fit,
            errorBuilder: (_, _, _) => Center(child: fallback),
          );
        },
      ),
    );
  }
}

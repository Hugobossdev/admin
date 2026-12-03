import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/admin_api.dart';
import '../../core/maps/google_tile_map.dart';
import '../../core/operations_api.dart';
import '../../core/private_download.dart';
import '../orders/management/order_vocabulary.dart' show formatDateTime;
import '../shell/operation_actions.dart';
import '../shell/operation_form.dart';
import 'dispatch_labels.dart';
import 'driver_file_sections.dart';
import '../../ui/admin_tokens.dart';

/// Private operational details live only in this route and expire while visible.
/// Affiche le code de retrait par groupes de 3 chiffres : « 123 456 ».
String groupPickupCode(String code) =>
    code.length == 6 ? '${code.substring(0, 3)} ${code.substring(3)}' : code;

class DispatchDetail extends StatefulWidget {
  const DispatchDetail({
    super.key,
    required this.api,
    required this.id,
    this.driver = false,
  });
  final AdminApiClient api;
  final String id;
  final bool driver;
  @override
  State<DispatchDetail> createState() => _DispatchDetailState();
}

class _DispatchDetailState extends State<DispatchDetail>
    with WidgetsBindingObserver {
  Map<String, dynamic>? data;
  List<Map<String, dynamic>> offers = [];
  int historyPage = 1, offerPage = 1, generation = 0, ticks = 0;
  bool loading = true,
      busy = false,
      checking = false,
      visible = true,
      invalidated = false;
  String? error, code, downloadUrl, downloadKind, trackingState;
  DateTime? codeExpiry, downloadExpiry, mapExpiry;
  LatLng? mapPoint;
  final mapController = MapController();
  Timer? clock;
  late final int scopeRevision, sessionRevision;
  AdminApiClient get api => widget.api;
  bool get current =>
      mounted &&
      visible &&
      !invalidated &&
      scopeRevision == api.kitchenScope.revision &&
      sessionRevision == api.sessionVersion.value;
  bool get canWrite =>
      current &&
      api.kitchenScope.selectedId != null &&
      api.allows('dispatch.write');
  @override
  void initState() {
    super.initState();
    scopeRevision = api.kitchenScope.revision;
    sessionRevision = api.sessionVersion.value;
    WidgetsBinding.instance.addObserver(this);
    api.kitchenScope.addListener(contextChanged);
    api.sessionVersion.addListener(contextChanged);
    clock = Timer.periodic(const Duration(seconds: 1), (_) => tick());
    unawaited(load());
  }

  void clearPrivate() {
    code = null;
    codeExpiry = null;
    downloadUrl = null;
    downloadExpiry = null;
    downloadKind = null;
    clearMap();
  }

  void clearMap() {
    mapPoint = null;
    mapExpiry = null;
  }

  void contextChanged() {
    generation++;
    invalidated = true;
    if (mounted) {
      setState(() {
        clearPrivate();
        data = null;
        offers = [];
        loading = false;
        error = 'Le périmètre ou la session a changé. Ferme cette vue puis rouvre le dossier.';
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    visible = state == AppLifecycleState.resumed;
    generation++;
    if (!visible) {
      setState(() {
        clearPrivate();
        data = null;
        offers = [];
        loading = false;
      });
    } else if (current) {
      unawaited(load());
    }
  }

  @override
  void dispose() {
    generation++;
    clock?.cancel();
    clearPrivate();
    WidgetsBinding.instance.removeObserver(this);
    api.kitchenScope.removeListener(contextChanged);
    api.sessionVersion.removeListener(contextChanged);
    mapController.dispose();
    super.dispose();
  }

  void tick() {
    if (!current || (code == null && downloadUrl == null && mapPoint == null)) {
      return;
    }
    final now = DateTime.now();
    setState(() {
      if (codeExpiry != null && !codeExpiry!.isAfter(now)) {
        code = null;
        codeExpiry = null;
      }
      if (downloadExpiry != null && !downloadExpiry!.isAfter(now)) {
        downloadUrl = null;
        downloadExpiry = null;
        downloadKind = null;
      }
      if (mapExpiry != null && !mapExpiry!.isAfter(now)) {
        clearMap();
        trackingState = 'STALE';
      }
    });
    if (++ticks % 5 == 0 &&
        (code != null || mapPoint != null) &&
        !checking &&
        !busy &&
        !loading) {
      unawaited(recheck());
    }
  }

  Future<void> recheck() async {
    checking = true;
    final gen = generation;
    try {
      if (code != null) {
        final fresh = await api.dispatchDetail(widget.id, page: historyPage);
        if (!current || gen != generation) return;
        if (fresh['pickup']?['state'] != 'VALID' ||
            fresh['pickup']?['eligible'] != true ||
            DateTime.tryParse('${fresh['pickup']?['expiresAt']}') !=
                codeExpiry) {
          code = null;
          codeExpiry = null;
        }
        setState(() => data = fresh);
      }
      if (mapPoint != null) {
        final fresh = await api.get(
          '/admin/dispatch/jobs/${widget.id}/tracking',
          authenticated: true,
        );
        if (!current || gen != generation) return;
        setState(() {
          trackingState = fresh['state'];
          if (fresh['state'] != 'FRESH' ||
              DateTime.tryParse('${fresh['point']?['expiresAt']}') !=
                  mapExpiry) {
            clearMap();
          }
        });
      }
    } catch (e) {
      if (current && gen == generation) {
        setState(() {
          clearPrivate();
          if (e is AdminApiException && [401, 403].contains(e.statusCode)) {
            data = null;
            offers = [];
          }
          trackingState = 'UNAVAILABLE';
          error = 'Autorisation non vérifiée. Actualise le dossier.';
        });
      }
    } finally {
      checking = false;
    }
  }

  Future<void> load() async {
    if (!current) return;
    final gen = ++generation;
    setState(() {
      loading = true;
      error = null;
      clearPrivate();
      data = null;
      offers = [];
      trackingState = null;
    });
    try {
      final detail = widget.driver
          ? await api.driverDossier(widget.id, page: historyPage)
          : await api.dispatchDetail(widget.id, page: historyPage);
      final rows = widget.driver
          ? <Map<String, dynamic>>[]
          : await api.dispatchOffers(widget.id, page: offerPage);
      if (!current || gen != generation) return;
      setState(() {
        data = detail;
        offers = rows;
      });
    } catch (e) {
      if (current && gen == generation) setState(() => error = message(e));
    } finally {
      if (current && gen == generation) setState(() => loading = false);
    }
  }

  String message(Object e) => e is AdminApiException
      ? e.message
      : 'Chargement impossible. Vérifie le réseau puis actualise.';
  Future<void> sensitive(Future<void> Function(int gen) work) async {
    if (!current || busy || loading) return;
    final gen = ++generation;
    setState(() {
      busy = true;
      error = null;
      clearPrivate();
    });
    try {
      await work(gen);
    } catch (e) {
      if (current && gen == generation) {
        setState(() {
          clearPrivate();
          if (e is AdminApiException && [401, 403].contains(e.statusCode)) {
            data = null;
            offers = [];
          }
          error = message(e);
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> issueCode() => sensitive((gen) async {
    final result = await api.pickupCode('${data!['delivery']['orderId']}');
    // Re-read the state so a simultaneous transfer cannot display an obsolete proof.
    final fresh = await api.dispatchDetail(widget.id, page: historyPage);
    if (!current || gen != generation) return;
    final expiry = DateTime.parse(result['expiresAt']);
    setState(() {
      data = fresh;
      if (fresh['pickup']?['state'] == 'VALID' &&
          DateTime.tryParse('${fresh['pickup']?['expiresAt']}') == expiry &&
          expiry.isAfter(DateTime.now())) {
        code = result['code'];
        codeExpiry = expiry;
      } else {
        error = 'La mission a changé. Actualise avant de réémettre un code.';
      }
    });
  });
  Future<void> showMap() => sensitive((gen) async {
    final tracking = await api.get(
      '/admin/dispatch/jobs/${widget.id}/tracking',
      authenticated: true,
    );
    if (!current || gen != generation) return;
    setState(() => trackingState = '${tracking['state']}');
    if (tracking['state'] != 'FRESH') return;
    // The authorised point itself is drawn on map tiles: the coordinates stay
    // in this dialog and are never sent to the map provider.
    final point = tracking['point'];
    final lat = point is Map ? point['latitude'] : null;
    final lng = point is Map ? point['longitude'] : null;
    final expiry = DateTime.tryParse(
      '${point is Map ? point['expiresAt'] : ''}',
    );
    if (lat is! num ||
        lng is! num ||
        lat.abs() > 90 ||
        lng.abs() > 180 ||
        expiry == null ||
        !expiry.isAfter(DateTime.now())) {
      throw const FormatException();
    }
    setState(() {
      mapPoint = LatLng(lat.toDouble(), lng.toDouble());
      mapExpiry = expiry;
    });
  });
  Future<void> document(Map doc) => privateLink(
    '/admin/drivers/${widget.id}/documents/${doc['fileId']}/download-url',
    dispatchLabel(doc['kind']),
  );
  static const proofPhotoKind = 'Photo de remise';
  Future<void> proofPhoto() => privateLink(
    '/admin/dispatch/jobs/${widget.id}/proof-photo',
    proofPhotoKind,
  );

  /// Short-lived private link (driver document or handover photo).
  Future<void> privateLink(String path, String kind) => sensitive((gen) async {
    final started = DateTime.now();
    final result = await api.get(path, authenticated: true);
    if (!current || gen != generation) return;
    final uri = Uri.tryParse('${result['url']}');
    final seconds = result['expiresIn'];
    if (uri == null ||
        uri.userInfo.isNotEmpty ||
        uri.host.isEmpty ||
        !(uri.scheme == 'https' ||
            uri.scheme == 'http' &&
                ['localhost', '127.0.0.1'].contains(uri.host)) ||
        seconds is! int ||
        seconds < 1 ||
        seconds > 120) {
      throw const FormatException();
    }
    final expiry = started.add(Duration(seconds: seconds));
    if (!expiry.isAfter(DateTime.now())) throw const FormatException();
    setState(() {
      downloadUrl = uri.toString();
      downloadExpiry = expiry;
      downloadKind = kind;
    });
  });
  Future<void> act(OperationAction action, Map<String, dynamic> row) async {
    setState(clearPrivate);
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => OperationDialog(api: api, action: action, record: row),
    );
    if (current) await load();
  }

  Widget heading(String title) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 10),
    child: Text(title, style: Theme.of(context).textTheme.titleMedium),
  );
  Widget pair(String label, Object? value) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: SelectableText('$label : ${dispatchLabel(value)}'),
  );
  String date(Object? value) =>
      DateTime.tryParse('$value')?.toLocal().toString().split('.').first ??
      'Non renseignée';
  Widget pager(int page, bool more, void Function(int) change) =>
      !more && page == 1
      ? const SizedBox.shrink()
      : Wrap(
          spacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton(
              onPressed: busy || loading || page <= 1
                  ? null
                  : () => change(page - 1),
              child: const Text('Précédent'),
            ),
            Text('Page $page'),
            TextButton(
              onPressed: busy || loading || !more
                  ? null
                  : () => change(page + 1),
              child: const Text('Suivant'),
            ),
          ],
        );
  List<Widget> driverBody() {
    final p = Map<String, dynamic>.from(data!['profile']);
    final history = data!['history'] as List? ?? [];
    return [
      Text('${p['fullName']}', style: Theme.of(context).textTheme.titleLarge),
      pair('Dossier', p['status']),
      pair('Disponibilité', p['availability']),
      pair(
        'Dernière activité',
        p['lastSeenAt'] == null
            ? 'jamais'
            : formatDateTime(DateTime.tryParse('${p['lastSeenAt']}')),
      ),
      pair('Ville', p['city']),
      pair('Véhicule', p['vehicleType']),
      pair('Immatriculation', p['vehiclePlate']),
      if (p['rejectionReason'] != null) pair('Motif', p['rejectionReason']),
      pair('Missions actives', data!['activeDeliveries']),
      const Text(
        'La suspension exige zéro mission active. Transfère avant retrait ; après retrait, termine la prise en charge. La réactivation laisse le livreur hors ligne.',
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final a in operationsFor(
            '/admin/drivers',
            p,
            'ADMIN',
          ).where((a) => api.allows(a.permission)))
            OutlinedButton(
              onPressed: busy ? null : () => act(a, p),
              child: Text(a.title),
            ),
        ],
      ),
      ...driverFileSections(
        context,
        data!,
        onError: (e) => setState(() => error = '$e'),
      ),
      heading('Justificatifs privés'),
      if (!api.allows('drivers.write'))
        const Text(
          'Le droit de validation des dossiers est requis pour consulter les pièces.',
        ),
      if ((p['documents'] as List? ?? []).isEmpty)
        const Text('Aucun justificatif dans ce dossier.'),
      for (final doc in p['documents'] as List? ?? [])
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(dispatchLabel(doc['kind'])),
              if (api.allows('drivers.write'))
                OutlinedButton(
                  onPressed: busy ? null : () => document(doc),
                  child: const Text('Préparer le téléchargement'),
                ),
            ],
          ),
        ),
      ...privateLinkBlock(),
      heading('Historique des missions'),
      if (history.isEmpty) const Text('Aucune mission dans ce périmètre.'),
      for (final job in history.take(12)) mission(job),
      pager(historyPage, history.length > 12, (p) {
        historyPage = p;
        unawaited(load());
      }),
    ];
  }

  Widget mission(dynamic job) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        pair('Commande', job['orderId']),
        pair('Livraison', job['status']),
        pair('Date', date(job['createdAt'])),
        if (api.allows('dispatch.read'))
          TextButton(
            onPressed: () async {
              setState(clearPrivate);
              await showDialog<void>(
                context: context,
                builder: (_) => DispatchDetail(api: api, id: job['id']),
              );
              if (current) await load();
            },
            child: const Text('Ouvrir la mission'),
          ),
        const Divider(),
      ],
    ),
  );
  List<Widget> privateLinkBlock() => [
    if (downloadUrl != null) ...[
      Text(
        '$downloadKind — lien privé valable encore ${downloadExpiry!.difference(DateTime.now()).inSeconds} s.',
      ),
      FilledButton.icon(
        onPressed: () {
          try {
            openPrivateDownload(downloadUrl!);
          } catch (e) {
            setState(() => error = '$e');
          }
        },
        icon: const Icon(Icons.download_outlined),
        label: Text(
          downloadKind == proofPhotoKind
              ? 'Ouvrir la photo'
              : 'Télécharger la pièce',
        ),
      ),
      const Text(
        'Si le navigateur bloque l’ouverture, autorise les téléchargements pour ce site.',
      ),
    ],
  ];

  List<Widget> jobBody() {
    final d = Map<String, dynamic>.from(data!['delivery']);
    final pickup = data!['pickup'] as Map? ?? {};
    final incidents = data!['incidents'] as List? ?? [];
    return [
      Text(
        dispatchLabel(d['status']),
        style: Theme.of(context).textTheme.titleLarge,
      ),
      pair('Commande', d['orderId']),
      pair('Livreur', d['driverId']),
      if (['FAILED', 'RETURN_REQUIRED'].contains(d['status']))
        pair('Motif de l’échec', d['failureReason'] ?? 'OTHER'),
      pair('Préparation', data!['order']['productionStatus']),
      pair('Paiement', data!['order']['paymentStatus']),
      pair('Rémunération prévue (XOF)', d['fee']),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final a in operationsFor(
            '/admin/dispatch/jobs',
            d,
            'STAFF',
          ).where((a) => canWrite))
            OutlinedButton(
              onPressed: busy ? null : () => act(a, d),
              child: Text(a.title),
            ),
        ],
      ),
      if (api.kitchenScope.selectedId == null)
        const Text('Sélectionne une cuisine pour effectuer une action.'),
      if (d['hasProofPhoto'] == true) ...[
        heading('Remise'),
        OutlinedButton.icon(
          key: const ValueKey('proof-photo'),
          onPressed: busy ? null : proofPhoto,
          icon: const Icon(Icons.photo_outlined),
          label: const Text('Voir la photo de remise'),
        ),
        ...privateLinkBlock(),
      ],
      heading('Retrait en cuisine'),
      pair('Code', pickup['state']),
      if (pickup['expiresAt'] != null)
        pair('Échéance', date(pickup['expiresAt'])),
      if (pickup['eligible'] == true) ...[
        const Text(
          'Émets le code lors de la remise au livreur attribué. Un nouveau code remplace le précédent. Dely confirme le retrait.',
        ),
        if (canWrite)
          OutlinedButton.icon(
            onPressed: busy ? null : issueCode,
            icon: const Icon(Icons.key_outlined),
            label: Text(
              pickup['state'] == 'NONE'
                  ? 'Émettre le code de retrait'
                  : 'Remplacer le code de retrait',
            ),
          ),
      ] else
        const Text(
          'Code indisponible : la commande doit être prête, payée et attribuée avant retrait.',
        ),
      if (code != null) ...[
        const SizedBox(height: 10),
        SelectableText(
          groupPickupCode(code!),
          key: const ValueKey('pickup-code'),
          style: const TextStyle(
            fontSize: 40,
            fontWeight: FontWeight.w800,
            letterSpacing: 4,
          ),
        ),
        // Same code as a QR: Dely scans it instead of typing the figures.
        Semantics(
          label: 'QR du code de retrait',
          child: QrImageView(
            key: const ValueKey('pickup-qr'),
            data: code!,
            size: 180,
            backgroundColor: Colors.white,
          ),
        ),
        Text(
          'Valable jusqu’à ${TimeOfDay.fromDateTime(codeExpiry!.toLocal()).format(context)} · ${pickup['attemptsRemaining']} essais restants',
        ),
        TextButton(
          onPressed: () => setState(() {
            code = null;
            codeExpiry = null;
          }),
          child: const Text('Masquer le code'),
        ),
      ],
      heading('Offres'),
      if (offers.isEmpty) const Text('Aucune offre.'),
      for (final o in offers.take(12))
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              pair('Livreur', o['driverId']),
              pair('Offre', o['status']),
              pair('Expire le', date(o['expiresAt'])),
            ],
          ),
        ),
      pager(offerPage, offers.length > 12, (p) {
        offerPage = p;
        unawaited(load());
      }),
      if (canWrite && d['status'] == 'OFFERED')
        TextButton(
          onPressed: busy
              ? null
              : () async {
                  await sensitive((_) async {
                    await api.request(
                      'POST',
                      '/admin/dispatch/jobs/${widget.id}/expire-offers',
                      body: {},
                      authenticated: true,
                    );
                  });
                  if (current && error == null) await load();
                },
          child: const Text('Vérifier les offres expirées'),
        ),
      heading('Incidents signalés par Dely'),
      if (incidents.isEmpty) const Text('Aucun incident signalé.'),
      for (final i in incidents.take(12))
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              pair('Incident', i['type']),
              pair('État', i['status']),
              pair('Description', i['description']),
              pair('Date', date(i['createdAt'])),
            ],
          ),
        ),
      pager(historyPage, incidents.length > 12, (p) {
        historyPage = p;
        unawaited(load());
      }),
      heading('Suivi autorisé'),
      const Text(
        'Instantané sur demande, si le livreur a consenti au suivi et si sa position date de moins de 90 secondes.',
      ),
      OutlinedButton.icon(
        onPressed: busy ? null : showMap,
        icon: const Icon(Icons.map_outlined),
        label: const Text('Consulter la position'),
      ),
      if (trackingState != null) pair('Suivi', trackingState),
      if (mapPoint != null) ...[
        SizedBox(
          height: 280,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: GoogleTileMap(
              // A new point must recentre the map.
              key: ValueKey(mapPoint),
              controller: mapController,
              center: mapPoint!,
              zoom: 15,
              markers: [
                Marker(
                  point: mapPoint!,
                  width: 44,
                  height: 44,
                  child: const CircleAvatar(
                    backgroundColor: Colors.white,
                    child: Icon(
                      Icons.delivery_dining,
                      semanticLabel: 'Position du livreur',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Text(
          'Position : ${mapPoint!.latitude.toStringAsFixed(5)}, ${mapPoint!.longitude.toStringAsFixed(5)}',
        ),
        Text('Position valable jusqu’à ${date(mapExpiry)}'),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(widget.driver ? 'Dossier livreur' : 'Mission de livraison'),
      content: SizedBox(
        width: 720,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (loading || busy) const LinearProgressIndicator(),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    error!,
                    style: const TextStyle(color: AdminColors.errorText),
                  ),
                ),
              if (data != null) ...(widget.driver ? driverBody() : jobBody()),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy || loading || !current ? null : load,
          child: const Text('Actualiser'),
        ),
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Fermer'),
        ),
      ],
    ),
  );
}

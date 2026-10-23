import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../core/dispatch_tracking.dart';

class DispatchTrackingPanel extends StatefulWidget {
  const DispatchTrackingPanel({
    required this.api,
    required this.deliveryId,
    super.key,
  });
  final AdminApiClient api;
  final String deliveryId;
  @override
  State<DispatchTrackingPanel> createState() => _DispatchTrackingPanelState();
}

class _DispatchTrackingPanelState extends State<DispatchTrackingPanel>
    with WidgetsBindingObserver {
  DispatchTracking? tracking;
  DispatchMapImage? image;
  String? error;
  Timer? poll, expiry;
  int generation = 0;
  bool loading = false, mapping = false, foreground = true, validContext = true;
  void _dropImage() {
    final previous = image;
    image = null;
    if (previous != null) unawaited(MemoryImage(previous.bytes).evict());
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.api.sessionVersion.addListener(_context);
    widget.api.kitchenScope.addListener(_context);
    widget.api.liveVersion.addListener(_live);
    unawaited(_load());
  }

  void _clear() {
    generation++;
    poll?.cancel();
    expiry?.cancel();
    if (mounted) {
      setState(() {
        tracking = null;
        _dropImage();
        mapping = false;
        loading = false;
      });
    }
  }

  void _context() {
    validContext = false;
    _clear();
    if (mounted) {
      setState(
        () => error = 'Le contexte a changé. Ferme puis rouvre la mission.',
      );
    }
  }

  void _live() {
    if (!loading && !mapping && foreground && validContext) unawaited(_load());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (!foreground) {
      _clear();
    } else if (widget.api.accessToken != null && validContext) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    if (loading || mapping || !foreground || !validContext) return;
    final current = ++generation;
    poll?.cancel();
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final value = await widget.api.fetchDispatchTracking(widget.deliveryId);
      if (!mounted || current != generation) return;
      final point = value.position;
      if (point?.recordedAt != tracking?.position?.recordedAt ||
          point?.driverId != tracking?.position?.driverId ||
          point?.fresh != true) {
        _dropImage();
      }
      tracking = value;
      expiry?.cancel();
      if (point?.fresh == true) {
        expiry = Timer(point!.expiresAt.difference(DateTime.now()), () {
          if (mounted) {
            generation++;
            setState(() {
              tracking = DispatchTracking('STALE', null);
              _dropImage();
              mapping = false;
              loading = false;
            });
            poll?.cancel();
            poll = Timer(const Duration(seconds: 15), () => unawaited(_load()));
          }
        });
      }
    } catch (e) {
      if (mounted && current == generation) {
        tracking = null;
        _dropImage();
        error = e is AdminApiException ? e.message : 'Suivi GPS indisponible.';
      }
    } finally {
      if (mounted && current == generation) {
        setState(() => loading = false);
        poll = Timer(const Duration(seconds: 15), () => unawaited(_load()));
      }
    }
  }

  Future<void> _map() async {
    final point = tracking?.position;
    if (point == null ||
        !point.fresh ||
        mapping ||
        loading ||
        !validContext ||
        !foreground) {
      return;
    }
    poll?.cancel();
    final current = generation;
    setState(() {
      mapping = true;
      error = null;
      _dropImage();
    });
    try {
      final value = await widget.api.fetchDispatchMap(widget.deliveryId, point);
      if (mounted && current == generation && point.fresh) {
        setState(() => image = value);
      }
    } catch (e) {
      if (mounted && current == generation) {
        setState(
          () => error = e is AdminApiException
              ? e.message
              : e is FormatException
              ? e.message
              : 'Carte indisponible.',
        );
      }
    } finally {
      if (mounted && current == generation) {
        setState(() => mapping = false);
        poll = Timer(const Duration(seconds: 15), () => unawaited(_load()));
      }
    }
  }

  @override
  void didUpdateWidget(covariant DispatchTrackingPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.api != widget.api ||
        oldWidget.deliveryId != widget.deliveryId) {
      oldWidget.api.sessionVersion.removeListener(_context);
      oldWidget.api.kitchenScope.removeListener(_context);
      oldWidget.api.liveVersion.removeListener(_live);
      widget.api.sessionVersion.addListener(_context);
      widget.api.kitchenScope.addListener(_context);
      widget.api.liveVersion.addListener(_live);
      _clear();
      validContext = true;
      error = null;
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    generation++;
    poll?.cancel();
    expiry?.cancel();
    widget.api.sessionVersion.removeListener(_context);
    widget.api.kitchenScope.removeListener(_context);
    widget.api.liveVersion.removeListener(_live);
    WidgetsBinding.instance.removeObserver(this);
    _dropImage();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final point = tracking?.position;
    final fresh = point?.fresh == true;
    const labels = {
      'INACTIVE': 'Mission sans suivi actif',
      'NOT_AUTHORIZED': 'Localisation non autorisée',
      'UNAVAILABLE': 'Aucune position disponible',
      'STALE': 'Position expirée',
      'FRESH': 'Position récente autorisée',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        const Text(
          'Localisation de la mission',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        Text(
          loading
              ? 'Vérification du suivi…'
              : tracking == null
              ? 'Suivi indisponible'
              : fresh
              ? labels['FRESH']!
              : labels[tracking!.state == 'FRESH' ? 'STALE' : tracking!.state]!,
        ),
        if (fresh)
          Text(
            'Position reçue le ${point!.recordedAt.toLocal()} · effacement à expiration',
          ),
        if (error != null)
          Text(error!, style: const TextStyle(color: Color(0xFFD94A55))),
        Wrap(
          spacing: 8,
          children: [
            TextButton(
              onPressed: loading || mapping || !validContext ? null : _load,
              child: const Text('Actualiser le suivi'),
            ),
            OutlinedButton(
              onPressed: fresh && !mapping && !loading && validContext
                  ? _map
                  : null,
              child: Text(
                mapping
                    ? 'Chargement de la carte…'
                    : 'Afficher la carte Mapbox',
              ),
            ),
          ],
        ),
        const Text(
          'Dernière position autorisée uniquement. La carte est une image, sans itinéraire ni GPS simulé.',
        ),
        if (image != null && fresh && !loading)
          Image.memory(
            image!.bytes,
            fit: BoxFit.contain,
            semanticLabel:
                'Dernière position autorisée du livreur, carte Mapbox',
            gaplessPlayback: false,
            errorBuilder: (_, _, _) =>
                const Text('Image de carte illisible. Actualise le suivi.'),
          ),
      ],
    );
  }
}

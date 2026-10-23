import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../core/open_document.dart';
import '../../core/payout_proofs.dart';
import '../../core/private_document_link.dart';

class PayoutProofViewer extends StatefulWidget {
  const PayoutProofViewer({
    required this.api,
    required this.payoutId,
    required this.fileId,
    this.open = openPrivateDocument,
    super.key,
  });
  final AdminApiClient api;
  final String payoutId, fileId;
  final void Function(Uri) open;
  @override
  State<PayoutProofViewer> createState() => _PayoutProofViewerState();
}

class _PayoutProofViewerState extends State<PayoutProofViewer>
    with WidgetsBindingObserver {
  PrivateDocumentLink? link;
  String? error;
  bool busy = false;
  int revision = 0;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.api.sessionVersion.addListener(clear);
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (link?.expired == true) clear();
    });
  }

  void clear() {
    revision++;
    if (mounted) {
      setState(() {
        link = null;
        error = null;
        busy = false;
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) clear();
  }

  @override
  void didUpdateWidget(covariant PayoutProofViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fileId != widget.fileId ||
        oldWidget.payoutId != widget.payoutId) {
      clear();
    }
  }

  @override
  void dispose() {
    revision++;
    timer?.cancel();
    widget.api.sessionVersion.removeListener(clear);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> prepare() async {
    final current = ++revision;
    setState(() {
      busy = true;
      link = null;
      error = null;
    });
    try {
      final value = await widget.api.payoutProofLink(
        widget.payoutId,
        widget.fileId,
      );
      if (mounted && revision == current) {
        setState(() {
          if (!value.expired) {
            link = value;
          } else {
            error = 'Accès expiré. Demande un nouveau lien.';
          }
        });
      }
    } catch (e) {
      if (mounted && revision == current) {
        setState(
          () => error = e is AdminApiException
              ? e.message
              : 'Justificatif indisponible. Réessaie.',
        );
      }
    } finally {
      if (mounted && revision == current) setState(() => busy = false);
    }
  }

  void open() {
    if (link == null ||
        link!.expired ||
        widget.api.accessToken == null ||
        !widget.api.allows('finance.payout')) {
      clear();
      return;
    }
    try {
      widget.open(link!.uri);
    } catch (_) {
      setState(() => error = 'Ouverture impossible. Réessaie.');
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'Justificatif privé · accès temporaire de 2 minutes au maximum',
      ),
      if (error != null) Text(error!),
      Wrap(
        spacing: 8,
        children: [
          OutlinedButton(
            onPressed: busy || !widget.api.allows('finance.payout')
                ? null
                : prepare,
            child: Text(busy ? 'Chargement…' : 'Préparer un accès privé'),
          ),
          if (link != null)
            FilledButton(
              onPressed: open,
              child: const Text('Ouvrir le justificatif'),
            ),
        ],
      ),
    ],
  );
}

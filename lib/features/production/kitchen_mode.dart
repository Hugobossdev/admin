import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/admin_api.dart';
import '../../ui/admin_tokens.dart';
import '../orders/preparation_details.dart';
import '../shell/operation_records.dart';
import 'kitchen_alert.dart';
import 'ticket_detail.dart';

/// Colonnes du KDS, dans l'ordre de la cuisine.
const kdsColumns = [
  ('QUEUED', 'À préparer', AdminColors.info),
  ('PREPARING', 'En préparation', AdminColors.warningText),
  ('READY', 'Prêtes', AdminColors.success),
];

/// Tickets de la page affichée, filtrés par poste et blocage, par colonne.
Map<String, List<AdminKdsTicket>> groupKdsTickets(
  List<AdminKdsTicket> items, {
  String station = '',
  bool blockedOnly = false,
}) {
  final grouped = {for (final c in kdsColumns) c.$1: <AdminKdsTicket>[]};
  for (final ticket in items) {
    if (station.isNotEmpty &&
        !ticket.lines.any((l) => l['station'] == station)) {
      continue;
    }
    if (blockedOnly && !ticket.lines.any((l) => l['state'] == 'BLOCKED')) {
      continue;
    }
    grouped[ticket.status]?.add(ticket);
  }
  return grouped;
}

/// Écran cuisine plein écran pour une tablette tactile au poste : lu à
/// 1–2 m, gros chronos, une action par ticket. Il s'ouvre par-dessus la page
/// (même session en mémoire, même contrôleur rafraîchi par le temps réel).
class KitchenModeScreen extends StatefulWidget {
  const KitchenModeScreen({
    required this.api,
    required this.controller,
    required this.connected,
    this.station = '',
    this.alert = playKitchenAlert,
    super.key,
  });
  final AdminApiClient api;
  final AdminKdsController controller;
  final ValueListenable<bool> connected;
  final String station;

  /// Joué à l'arrivée d'un ticket à préparer.
  final VoidCallback alert;

  @override
  State<KitchenModeScreen> createState() => _KitchenModeScreenState();
}

class _KitchenModeScreenState extends State<KitchenModeScreen> {
  Timer? _tick;
  DateTime now = DateTime.now();

  // Retenu tant que l'application reste ouverte.
  static bool _sound = true;
  Set<String>? _known;

  void _arrivals() {
    final c = widget.controller;
    if (!c.all || c.loading || c.error != null) return;
    final queued = {
      for (final t in c.items)
        if (t.status == 'QUEUED') t.id,
    };
    final known = _known;
    if (_sound && known != null && !known.containsAll(queued)) widget.alert();
    _known = {...?known, ...queued};
  }

  @override
  void initState() {
    super.initState();
    // Les chronos avancent sans attendre une relecture du serveur.
    _tick = Timer.periodic(
      const Duration(seconds: 20),
      (_) => setState(() => now = DateTime.now()),
    );
    // La liste de la page est paginée (25) : ici, tous les tickets actifs.
    // Hors du build : le contrôleur notifie la page restée dessous.
    final controller = widget.controller..addListener(_arrivals);
    scheduleMicrotask(
      () => controller
        ..all = true
        ..load(),
    );
  }

  @override
  void dispose() {
    _tick?.cancel();
    final controller = widget.controller..removeListener(_arrivals);
    scheduleMicrotask(
      () => controller
        ..all = false
        ..load(),
    );
    super.dispose();
  }

  bool get _canAct =>
      widget.api.allows('production.write') &&
      widget.api.kitchenScope.canMutate;

  String _clock(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          Navigator.maybePop(context),
    },
    child: Focus(
      autofocus: true,
      child: Scaffold(
        backgroundColor: AdminColors.canvas,
        body: SafeArea(
          child: AnimatedBuilder(
            animation: widget.controller,
            builder: (context, _) {
              final grouped = groupKdsTickets(
                widget.controller.items,
                station: widget.station,
              );
              final wide = MediaQuery.sizeOf(context).width >= 900;
              final columns = [
                for (final c in kdsColumns)
                  _column(c.$2, c.$3, grouped[c.$1]!, scroll: wide),
              ];
              return Column(
                children: [
                  _header(),
                  if (!_canAct)
                    const _Notice(
                      'Lecture seule : choisis une cuisine (avec l’accès production) pour démarrer ou terminer un ticket.',
                    ),
                  if (widget.controller.error != null)
                    _Notice(widget.controller.error!, error: true),
                  Expanded(
                    child: wide
                        ? Padding(
                            padding: const EdgeInsets.all(AdminSpace.l),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (final (i, column) in columns.indexed) ...[
                                  if (i > 0)
                                    const SizedBox(width: AdminSpace.l),
                                  Expanded(child: column),
                                ],
                              ],
                            ),
                          )
                        : ListView(
                            padding: const EdgeInsets.all(AdminSpace.m),
                            children: [
                              for (final column in columns) ...[
                                column,
                                const SizedBox(height: AdminSpace.l),
                              ],
                            ],
                          ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );

  Widget _header() => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: AdminSpace.l,
      vertical: AdminSpace.s,
    ),
    decoration: const BoxDecoration(
      color: AdminColors.surface,
      border: Border(bottom: BorderSide(color: AdminColors.hairline)),
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(
            widget.station.isEmpty
                ? 'Cuisine · tous les postes'
                : 'Cuisine · poste ${widget.station}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: widget.connected,
          builder: (context, live, _) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                live ? Icons.circle : Icons.circle_outlined,
                size: 12,
                color: live ? AdminColors.success : AdminColors.muted,
              ),
              const SizedBox(width: 6),
              Text(
                live ? 'Temps réel' : 'Relecture 30 s',
                style: const TextStyle(fontSize: 16, color: AdminColors.muted),
              ),
            ],
          ),
        ),
        const SizedBox(width: AdminSpace.xl),
        Text(
          _clock(now),
          style: const TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(width: AdminSpace.m),
        IconButton(
          key: const Key('kitchen-mode-sound'),
          tooltip: _sound
              ? 'Couper le son des nouveaux tickets'
              : 'Activer le son des nouveaux tickets',
          iconSize: 28,
          constraints: const BoxConstraints(minWidth: 52, minHeight: 52),
          onPressed: () {
            setState(() => _sound = !_sound);
            if (_sound) widget.alert();
          },
          icon: Icon(
            _sound ? Icons.volume_up_outlined : Icons.volume_off_outlined,
          ),
        ),
        const SizedBox(width: AdminSpace.m),
        SizedBox(
          height: 52,
          child: OutlinedButton.icon(
            key: const Key('kitchen-mode-exit'),
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.fullscreen_exit),
            label: const Text('Quitter', style: TextStyle(fontSize: 16)),
          ),
        ),
      ],
    ),
  );

  Widget _column(
    String title,
    Color color,
    List<AdminKdsTicket> tickets, {
    required bool scroll,
  }) {
    final cards = [
      for (final t in tickets)
        Padding(
          padding: const EdgeInsets.only(bottom: AdminSpace.m),
          child: _ticket(t),
        ),
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AdminColors.surface,
        borderRadius: BorderRadius.circular(AdminRadius.card),
        border: Border.all(color: AdminColors.hairline),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AdminSpace.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: scroll ? MainAxisSize.max : MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(Icons.circle, size: 14, color: color),
                const SizedBox(width: AdminSpace.s),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  '${tickets.length}',
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    color: color,
                  ),
                ),
              ],
            ),
            const Divider(height: 24),
            if (tickets.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: AdminSpace.xl),
                child: Text(
                  'Aucun ticket',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 18, color: AdminColors.muted),
                ),
              )
            else if (scroll)
              Expanded(child: ListView(children: cards))
            else
              ...cards,
          ],
        ),
      ),
    );
  }

  Widget _ticket(AdminKdsTicket t) {
    final timing = kdsTiming(t, now);
    final late = timing?.late ?? false;
    final blocked = t.lines.any((l) => l['state'] == 'BLOCKED');
    final done = t.lines.where((l) => l['state'] == 'DONE').length;
    final alerts = [
      if (t.priority > 0) t.priority >= 2 ? 'URGENTE' : 'Priorité haute',
      if (t.isSandbox) 'Paiement test (aucun débit réel)',
      if (blocked) 'Article bloqué',
      if (t.preparationIssue != null) t.preparationIssue!,
    ];
    return Container(
      key: ValueKey('kitchen-ticket-${t.id}'),
      decoration: BoxDecoration(
        color: late ? const Color(0xFFFDECEE) : const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(AdminRadius.control),
        border: Border.all(
          color: late ? AdminColors.errorText : AdminColors.hairline,
          width: late ? 2 : 1,
        ),
      ),
      padding: const EdgeInsets.all(AdminSpace.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  shortenIds(t.orderId),
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (timing != null)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      timing.headline,
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w900,
                        color: late ? AdminColors.errorText : AdminColors.ink,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      timing.due,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: late ? FontWeight.w800 : FontWeight.w500,
                        color: late ? AdminColors.errorText : AdminColors.muted,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          if (alerts.isNotEmpty) ...[
            const SizedBox(height: AdminSpace.xs),
            Text(
              alerts.join(' · '),
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: AdminColors.errorText,
              ),
            ),
          ],
          const SizedBox(height: AdminSpace.s),
          // Le détail de préparation (exclusions, allergènes, consignes) garde
          // son widget partagé, agrandi pour la lecture à distance.
          MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.4)),
            child: PreparationDetails(
              items: t.orderedItems,
              instructions: t.instructions,
            ),
          ),
          if (t.lines.isNotEmpty) ...[
            const SizedBox(height: AdminSpace.s),
            Text(
              '$done/${t.lines.length} lignes terminées',
              style: const TextStyle(fontSize: 16, color: AdminColors.muted),
            ),
          ],
          const SizedBox(height: AdminSpace.m),
          _action(t),
        ],
      ),
    );
  }

  Widget _action(AdminKdsTicket t) {
    // Une relecture en cours ne bloque pas l'action ; une écriture, si.
    final ready = !widget.controller.mutating && t.preparationIssue == null;
    Widget big(Widget button) => SizedBox(height: 56, child: button);
    const label = TextStyle(fontSize: 18, fontWeight: FontWeight.w800);
    if (_canAct && t.status == 'QUEUED') {
      return big(
        FilledButton.icon(
          key: ValueKey('kitchen-start-${t.id}'),
          onPressed: ready ? () => widget.controller.start(t) : null,
          icon: const Icon(Icons.play_arrow_rounded),
          label: const Text('Démarrer', style: label),
        ),
      );
    }
    // « Prête » seulement quand le serveur l'accepterait : lignes faites et
    // contrôle qualité/emballage enregistré ; sinon on ouvre le suivi.
    if (_canAct && t.status == 'PREPARING' && t.linesComplete && t.checked) {
      return big(
        FilledButton.icon(
          key: ValueKey('kitchen-complete-${t.id}'),
          onPressed: ready ? () => widget.controller.complete(t) : null,
          icon: const Icon(Icons.check_rounded),
          label: const Text('Marquer prête', style: label),
        ),
      );
    }
    return big(
      OutlinedButton.icon(
        key: ValueKey('kitchen-details-${t.id}'),
        onPressed: widget.controller.mutating ? null : () => _details(t),
        icon: const Icon(Icons.list_alt_rounded),
        label: Text(
          _canAct && t.status == 'PREPARING'
              ? 'Lignes et contrôle'
              : 'Ouvrir le suivi',
          style: label,
        ),
      ),
    );
  }

  Future<void> _details(AdminKdsTicket t) async {
    await showDialog<void>(
      context: context,
      builder: (_) => KdsTicketDetail(api: widget.api, ticketId: t.id),
    );
    if (mounted && widget.controller.isCurrentContext) {
      await widget.controller.load();
    }
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.text, {this.error = false});
  final String text;
  final bool error;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    color: error ? const Color(0xFFFDECEE) : AdminColors.surface,
    padding: const EdgeInsets.symmetric(
      horizontal: AdminSpace.l,
      vertical: AdminSpace.s,
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 16,
        color: error ? AdminColors.errorText : AdminColors.muted,
      ),
    ),
  );
}

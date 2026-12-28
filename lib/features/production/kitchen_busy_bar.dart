import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../ui/admin_tokens.dart';

/// Mode « cuisine chargée » : l'équipe ajoute des minutes au délai annoncé
/// aux clients ; le serveur l'arrête seul au bout de deux heures.
class KitchenBusyBar extends StatefulWidget {
  const KitchenBusyBar({
    required this.load,
    required this.save,
    this.refresh,
    super.key,
  });
  final Future<KitchenBusy> Function() load;
  final Future<KitchenBusy> Function(int minutes) save;

  /// Rechargement à chaque signal : un autre écran a pu changer le mode.
  final Listenable? refresh;

  @override
  State<KitchenBusyBar> createState() => _KitchenBusyBarState();
}

class _KitchenBusyBarState extends State<KitchenBusyBar> {
  KitchenBusy? _state;
  bool _missing = false, _failed = false, _saving = false;
  String? _error;
  Timer? _end;

  @override
  void initState() {
    super.initState();
    widget.refresh?.addListener(_reload);
    _load();
  }

  void _reload() {
    if (!_saving && !_missing) _load();
  }

  @override
  void dispose() {
    widget.refresh?.removeListener(_reload);
    _end?.cancel();
    super.dispose();
  }

  void _apply(KitchenBusy state) {
    _end?.cancel();
    final until = state.until;
    // Le serveur coupe le mode à cette heure : l'écran suit sans rechargement.
    if (state.extraMinutes > 0 && until != null) {
      _end = Timer(until.difference(DateTime.now()), () {
        if (mounted) setState(() => _state = (extraMinutes: 0, until: null));
      });
    }
    _state = state;
  }

  Future<void> _load() async {
    try {
      final state = await widget.load();
      if (mounted) {
        setState(() {
          _failed = false;
          _apply(state);
        });
      }
    } on AdminApiException catch (e) {
      // Serveur plus ancien sans cette route : pas de bouton.
      if (mounted) {
        setState(() => e.statusCode == 404 ? _missing = true : _failed = true);
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _save(int minutes) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final state = await widget.save(minutes);
      if (mounted) setState(() => _apply(state));
    } on AdminApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Changement impossible. Réessaie.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  static String _hour(DateTime at) =>
      '${at.hour} h ${at.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    if (_missing) return const SizedBox.shrink();
    final state = _state;
    final Widget content;
    if (_failed) {
      content = Row(
        children: [
          const Expanded(child: Text('État « cuisine chargée » indisponible.')),
          TextButton(onPressed: _load, child: const Text('Réessayer')),
        ],
      );
    } else if (state == null) {
      return const SizedBox.shrink();
    } else if (state.extraMinutes > 0 && state.until != null) {
      content = Row(
        children: [
          const Icon(Icons.local_fire_department, color: AdminColors.brand),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Cuisine chargée : +${state.extraMinutes} min jusqu’à ${_hour(state.until!)}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          OutlinedButton(
            onPressed: _saving ? null : () => _save(0),
            child: const Text('Arrêter'),
          ),
        ],
      );
    } else {
      content = Align(
        alignment: Alignment.centerLeft,
        child: PopupMenuButton<int>(
          enabled: !_saving,
          tooltip: 'Ajouter des minutes au délai annoncé aux clients',
          onSelected: _save,
          itemBuilder: (_) => [
            for (final minutes in const [10, 15, 20, 30])
              PopupMenuItem(value: minutes, child: Text('+$minutes min')),
          ],
          child: const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.local_fire_department_outlined, size: 18),
                SizedBox(width: 6),
                Text('Cuisine chargée'),
                Icon(Icons.arrow_drop_down),
              ],
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          content,
          if (_error != null)
            Text(_error!, style: const TextStyle(color: AdminColors.errorText)),
        ],
      ),
    );
  }
}

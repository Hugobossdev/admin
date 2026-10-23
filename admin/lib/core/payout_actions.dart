import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'admin_api.dart';
import 'payout_api.dart';
import 'payout_journal.dart';

class PendingPayoutAction {
  PendingPayoutAction(
    this.id,
    this.key,
    Map<String, dynamic> body,
    this.createdAt,
  ) : bodyJson = jsonEncode(body);
  final String id, key, bodyJson;
  final DateTime createdAt;
  Map<String, dynamic> get body => jsonDecode(bodyJson) as Map<String, dynamic>;
  Map<String, dynamic> toJson() => {
    'id': id,
    'key': key,
    'body': body,
    'createdAt': createdAt.toIso8601String(),
  };
}

final _stores = Expando<PayoutActions>();

extension PayoutActionAccess on AdminApiClient {
  PayoutActions get payoutActions => _stores[this] ??= PayoutActions(this);
}

/// One immutable request per payout, retained across navigation and reload.
/// The journal contains neither auth tokens, file bytes nor signed URLs.
class PayoutActions extends ChangeNotifier {
  PayoutActions(
    this.api, {
    String? Function(String)? read,
    void Function(String, String)? write,
  }) : _read = read ?? readPayoutJournal,
       _write = write ?? writePayoutJournal {
    api.sessionVersion.addListener(_reset);
  }
  final AdminApiClient api;
  final String? Function(String) _read;
  final void Function(String, String) _write;
  final _pending = <String, PendingPayoutAction>{};
  final _busy = <String>{};
  String? _namespace;
  String? journalError;
  int _epoch = 0;
  PendingPayoutAction? pending(String id) {
    _restore();
    return _pending[id];
  }

  List<String> get pendingIds {
    _restore();
    return List.unmodifiable(_pending.keys);
  }

  bool busy(String id) => _busy.contains(id);

  void _restore() {
    final namespace = api.payoutRecoveryNamespace;
    if (namespace == _namespace) return;
    _namespace = namespace;
    _pending.clear();
    journalError = null;
    if (namespace == null) return;
    try {
      final raw = _read(namespace);
      if (raw == null) return;
      final rows = jsonDecode(raw);
      if (rows is! List || rows.length > 200) throw const FormatException();
      for (final row in rows) {
        if (row is! Map ||
            row['id'] is! String ||
            row['key'] is! String ||
            row['body'] is! Map<String, dynamic> ||
            row['createdAt'] is! String) {
          throw const FormatException();
        }
        final created = DateTime.parse(row['createdAt']);
        final item = PendingPayoutAction(
          row['id'],
          row['key'],
          row['body'],
          created,
        );
        _pending[item.id] = item;
      }
    } catch (_) {
      journalError = 'Journal de reprise inaccessible. Aucune nouvelle validation autorisée ; fais rapprocher les règlements.';
    }
  }

  void _persist() {
    if (_namespace != null) {
      try {
        _write(
          _namespace!,
          jsonEncode(_pending.values.map((e) => e.toJson()).toList()),
        );
        journalError = null;
      } catch (_) {
        journalError = 'Enregistrement de la reprise impossible. Réessaie dans ce navigateur avant de valider.';
        throw const AdminApiException(
          409,
          'RECOVERY_STORAGE',
          'La sauvegarde de reprise est indisponible.',
        );
      }
    }
  }

  void _reset() {
    _epoch++;
    _namespace = null;
    _pending.clear();
    _busy.clear();
    journalError = null;
    notifyListeners();
  }

  void _authorize() {
    if (!api.allows('finance.payout') || api.accessToken == null) {
      throw const AdminApiException(
        403,
        'FORBIDDEN',
        'Permission de règlement requise.',
      );
    }
  }

  Future<void> submit(
    DriverPayout payout,
    String action,
    String reason, {
    Map<String, dynamic> payment = const {},
  }) async {
    _authorize();
    _restore();
    if (_namespace == null) {
      throw const AdminApiException(
        409,
        'RECOVERY_IDENTITY',
        'Recharge ton profil avant de valider un règlement.',
      );
    }
    if (journalError != null ||
        _pending.containsKey(payout.id) ||
        busy(payout.id)) {
      throw const AdminApiException(
        409,
        'PAYOUT_PENDING',
        'Résous la demande en cours avant toute nouvelle validation.',
      );
    }
    final allowed =
        {
          'REQUESTED': ['approve', 'reject'],
          'APPROVED': ['process', 'reject'],
          'PROCESSING': ['confirm_paid'],
        }[payout.status] ??
        [];
    if (!allowed.contains(action) ||
        reason.trim().length < 3 ||
        reason.trim().length > 500) {
      throw const AdminApiException(
        400,
        'INVALID_ACTION',
        'Action ou motif invalide.',
      );
    }
    _pending[payout.id] = PendingPayoutAction(payout.id, api.newMutationKey(), {
      ...payment,
      'action': action,
      'expectedVersion': payout.version,
      'reason': reason.trim(),
    }, DateTime.now().toUtc());
    _persist(); // Must succeed before any financial request is sent.
    notifyListeners();
    await _send(payout.id);
  }

  Future<void> _send(String id) async {
    _authorize();
    final pending = _pending[id];
    if (pending == null || busy(id)) return;
    if (DateTime.now().difference(pending.createdAt) >
        const Duration(days: 6)) {
      throw const AdminApiException(
        409,
        'RECOVERY_EXPIRED',
        'Demande ancienne : rapprochement requis avant toute autre action.',
      );
    }
    final epoch = _epoch;
    _busy.add(id);
    notifyListeners();
    try {
      final data = await api.post(
        '/admin/finance/payouts/${Uri.encodeComponent(id)}/actions',
        body: pending.body,
        authenticated: true,
        idempotencyKey: pending.key,
      );
      if (epoch != _epoch) return;
      if (data is! Map<String, dynamic> ||
          DriverPayout.fromJson(data).id != id) {
        throw const AdminApiException(
          502,
          'INVALID_RECEIPT',
          'Réponse invalide : relis le reçu.',
        );
      }
      _pending.remove(id);
      _persist();
    } on AdminApiException catch (e) {
      // A network/5xx/409 response is never evidence that the action failed.
      // A business rejection from this exact request can be corrected safely.
      if (epoch == _epoch && [400, 403, 404, 422].contains(e.statusCode)) {
        _pending.remove(id);
        _persist();
      }
      rethrow;
    } finally {
      if (epoch == _epoch) {
        _busy.remove(id);
        notifyListeners();
      }
    }
  }

  Future<bool> recover(String id, {bool retry = false}) async {
    _authorize();
    _restore();
    final pending = _pending[id];
    if (pending == null || busy(id)) return false;
    final epoch = _epoch;
    _busy.add(id);
    notifyListeners();
    var missing = false;
    try {
      final data = await api.get(
        '/admin/finance/payouts/${Uri.encodeComponent(id)}/receipts/${pending.key}',
        authenticated: true,
      );
      if (epoch != _epoch) return false;
      if (data is! Map<String, dynamic> ||
          DriverPayout.fromJson(data).id != id) {
        throw const AdminApiException(502, 'INVALID_RECEIPT', 'Reçu invalide.');
      }
      _pending.remove(id);
      _persist();
      return true;
    } on AdminApiException catch (e) {
      if (e.statusCode != 404) rethrow;
      missing = true;
      // A later version proves that this immutable expectedVersion can no
      // longer commit. Reconcile with current state without minting a retry.
      final current = await api.get(
        '/admin/finance/payouts/${Uri.encodeComponent(id)}',
        authenticated: true,
      );
      if (epoch != _epoch) return false;
      if (current is! Map<String, dynamic>) {
        throw const AdminApiException(
          502,
          'INVALID_PAYOUT',
          'État actuel indisponible.',
        );
      }
      final payout = DriverPayout.fromJson(current);
      if (payout.id != id) {
        throw const AdminApiException(
          502,
          'INVALID_PAYOUT',
          'Règlement incohérent.',
        );
      }
      if (payout.version > (pending.body['expectedVersion'] as int)) {
        _pending.remove(id);
        _persist();
        return true;
      }
    } finally {
      if (epoch == _epoch) {
        _busy.remove(id);
        notifyListeners();
      }
    }
    if (missing && retry && epoch == _epoch) {
      _persist();
      await _send(id);
      return !_pending.containsKey(id);
    }
    return false;
  }

  @override
  void dispose() {
    api.sessionVersion.removeListener(_reset);
    super.dispose();
  }
}

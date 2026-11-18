import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'admin_api.dart';

String immutablePayload(Map<String, dynamic> payload) {
  dynamic sorted(dynamic value) => value is Map
      ? {
          for (final key in value.keys.cast<String>().toList()..sort())
            key: sorted(value[key]),
        }
      : value is List
      ? value.map(sorted).toList()
      : value;
  return jsonEncode(sorted(payload));
}

class AdminMutationIntent {
  AdminMutationIntent({
    required this.key,
    required this.operation,
    required this.resourceId,
    required this.kitchenId,
    required Map<String, dynamic> payload,
    required this.state,
    this.result,
    this.lastStatus,
    this.failureReason,
    this.createdAt,
    this.updatedAt,
  }) : payloadJson = immutablePayload(payload);
  final String? failureReason;
  final DateTime? createdAt, updatedAt;
  final String key;
  final String operation;
  final String resourceId;
  final String kitchenId;
  final String payloadJson;
  final String state;
  final dynamic result;
  final int? lastStatus;
  Map<String, dynamic> get payload =>
      jsonDecode(payloadJson) as Map<String, dynamic>;
  bool get terminal => state == 'CONFIRMED' || state == 'FAILED';
  factory AdminMutationIntent.fromJson(Map<String, dynamic> json) {
    if (json['key'] is! String ||
        json['payload'] is! Map<String, dynamic> ||
        ![
          'PREPARED',
          'IN_PROGRESS',
          'UNKNOWN',
          'CONFIRMED',
          'FAILED',
        ].contains(json['state'])) {
      throw const AdminApiException(
        502,
        'INVALID_INTENT',
        'Réponse de reprise invalide.',
      );
    }
    return AdminMutationIntent(
      key: json['key'] as String,
      operation: json['operation'] as String,
      resourceId: json['resourceId'] as String,
      kitchenId: json['kitchenId'] as String,
      payload: json['payload'] as Map<String, dynamic>,
      state: json['state'] as String,
      result: json['result'],
      lastStatus: json['lastStatus'] as int?,
      failureReason: json['failureReason'] as String?,
      createdAt: DateTime.tryParse('${json['createdAt']}'),
      updatedAt: DateTime.tryParse('${json['updatedAt']}'),
    );
  }
}

class AdminMutationStore extends ChangeNotifier {
  AdminMutationStore(this.api);
  final AdminApiClient api;
  final query = AdminListQuery();
  List<AdminMutationIntent> items = const [];
  final Map<String, AdminMutationIntent> _pending = {};
  final Map<String, Future<dynamic>> _running = {};
  bool loading = false;
  String? error;
  int _generation = 0;
  int _loadId = 0;
  bool _disposed = false;
  bool busy(String resourceId) => _running.containsKey(resourceId);

  void _remember(AdminMutationIntent intent) {
    if (!intent.terminal) {
      _pending[intent.resourceId] = intent;
    } else {
      if (_pending[intent.resourceId]?.key == intent.key) {
        _pending.remove(intent.resourceId);
      }
    }
    final index = items.indexWhere((item) => item.key == intent.key);
    if (index < 0) query.total++;
    items = index < 0
        ? [intent, ...items]
        : [...items.take(index), intent, ...items.skip(index + 1)];
    notifyListeners();
  }

  Future<void> load({int? page}) async {
    if (_disposed || !api.kitchenScope.hasAccess || api.accessToken == null) {
      return;
    }
    if (page != null) query.page = page;
    final generation = _generation;
    final scope = api.kitchenScope.revision;
    final loadId = ++_loadId;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final response = await api.get(
        '/admin/mutation-intents?page=${query.page}&limit=${query.limit}',
        authenticated: true,
      );
      if (_disposed ||
          generation != _generation ||
          scope != api.kitchenScope.revision ||
          loadId != _loadId) {
        return;
      }
      if (response is! Map<String, dynamic> ||
          response['items'] is! List ||
          response['total'] is! int) {
        throw const AdminApiException(
          502,
          'INVALID_INTENTS',
          'Liste des reprises invalide.',
        );
      }
      if (!query.acceptTotal(response['total'] as int)) {
        await load();
        return;
      }
      items = (response['items'] as List)
          .map(
            (item) =>
                AdminMutationIntent.fromJson(item as Map<String, dynamic>),
          )
          .toList();
      for (final item in items) {
        if (!item.terminal) _pending[item.resourceId] = item;
      }
    } catch (exception) {
      if (generation == _generation &&
          scope == api.kitchenScope.revision &&
          loadId == _loadId) {
        error = exception is AdminApiException
            ? exception.message
            : 'Reprises indisponibles.';
      }
    } finally {
      if (!_disposed && generation == _generation && loadId == _loadId) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<AdminMutationIntent> _read(String key) async {
    final kitchen = api.kitchenScope.selectedId;
    final response = await api.get(
      '/admin/mutation-intents/$key${kitchen == null ? '' : '?kitchenId=$kitchen'}',
      authenticated: true,
    );
    if (response is! Map<String, dynamic>) {
      throw const AdminApiException(502, 'INVALID_INTENT', 'Reprise invalide.');
    }
    return AdminMutationIntent.fromJson(response);
  }

  Future<dynamic> run(
    String operation,
    String resourceId,
    Map<String, dynamic> payload,
  ) {
    final old = _pending[resourceId];
    if (old != null &&
        (old.operation != operation ||
            old.payloadJson != immutablePayload(payload))) {
      return Future.error(
        const AdminApiException(
          409,
          'PENDING_MUTATION',
          'Une opération reste à vérifier pour cette ressource. Son contenu ne peut pas changer.',
        ),
      );
    }
    final running = _running[resourceId];
    if (running != null) return running;
    final selected = api.kitchenScope.selectedId;
    if (selected == null || !api.kitchenScope.canMutate) {
      return Future.error(
        const AdminApiException(
          409,
          'SELECT_KITCHEN',
          'Choisis une cuisine avant cette action.',
        ),
      );
    }
    final intent =
        old ??
        AdminMutationIntent(
          key: api.newMutationKey(),
          operation: operation,
          resourceId: resourceId,
          kitchenId: selected,
          payload: payload,
          state: 'PREPARED',
        );
    if (intent.kitchenId != selected) {
      return Future.error(
        const AdminApiException(
          409,
          'KITCHEN_CONTEXT_CHANGED',
          'Choisis la cuisine de cette opération.',
        ),
      );
    }
    _pending[resourceId] = intent;
    return _single(intent, () => _perform(intent, prepare: true));
  }

  Future<dynamic> _single(
    AdminMutationIntent intent,
    Future<dynamic> Function() action,
  ) {
    final existing = _running[intent.resourceId];
    if (existing != null) return existing;
    // Defer execution until the map contains the future, closing the double-click window.
    late final Future<dynamic> task;
    task = Future<dynamic>.microtask(action).whenComplete(() {
      if (identical(_running[intent.resourceId], task)) {
        _running.remove(intent.resourceId);
      }
      notifyListeners();
    });
    _running[intent.resourceId] = task;
    notifyListeners();
    return task;
  }

  Future<dynamic> _perform(
    AdminMutationIntent original, {
    required bool prepare,
  }) async {
    final generation = _generation;
    final scope = api.kitchenScope.revision;
    void current() {
      if (_disposed ||
          generation != _generation ||
          scope != api.kitchenScope.revision) {
        throw const AdminApiException(
          409,
          'KITCHEN_CONTEXT_CHANGED',
          'Le contexte a changé. Vérifie les reprises après reconnexion.',
        );
      }
    }

    var intent = original;
    var registered = !prepare;
    try {
      if (prepare) {
        final response = await api.post(
          '/admin/mutation-intents',
          authenticated: true,
          body: {
            'key': intent.key,
            'operation': intent.operation,
            'resourceId': intent.resourceId,
            'kitchenId': intent.kitchenId,
            'payload': intent.payload,
          },
        );
        current();
        intent = AdminMutationIntent.fromJson(response as Map<String, dynamic>);
        registered = true;
        _remember(intent);
      }
      // Always read the receipt before any retry, including a restored intention.
      intent = await _read(intent.key);
      current();
      _remember(intent);
      if (!intent.terminal) {
        final response = await api.post(
          '/admin/mutation-intents/${intent.key}/execute',
          authenticated: true,
          body: {'kitchenId': intent.kitchenId},
          idempotencyKey: intent.key,
        );
        current();
        intent = AdminMutationIntent.fromJson(response as Map<String, dynamic>);
        _remember(intent);
      }
      if (intent.state == 'FAILED') {
        throw AdminApiException(
          intent.lastStatus ?? 409,
          'MUTATION_REJECTED',
          'Cette intention a été refusée sans confirmation d’effet. Vérifie les données avant une nouvelle intention.',
        );
      }
      if (intent.state != 'CONFIRMED') {
        throw const AdminApiException(
          409,
          'MUTATION_UNKNOWN',
          'Résultat non confirmé. Vérifie cette même opération dans les reprises.',
        );
      }
      error = null;
      _pending.remove(intent.resourceId);
      // Acknowledgement failure never changes an already confirmed business result.
      unawaited(acknowledge(intent).catchError((Object _) {}));
      return intent.result;
    } catch (exception) {
      current();
      // An HTTP failure may follow a committed effect. Re-read once; never invent
      // a new UUID or blindly resend the operation after a timeout.
      try {
        final receipt = await _read(original.key);
        current();
        _remember(receipt);
        if (receipt.state == 'CONFIRMED') {
          error = null;
          unawaited(acknowledge(receipt).catchError((Object _) {}));
          return receipt.result;
        }
      } on AdminApiException catch (readError) {
        current();
        if (!registered &&
            readError.statusCode == 404 &&
            exception is AdminApiException &&
            [400, 403, 404, 409, 422].contains(exception.statusCode)) {
          _pending.remove(original.resourceId);
        }
      } catch (_) {
        current();
      }
      error = exception is AdminApiException
          ? exception.message
          : 'Résultat non confirmé. Vérifie les reprises.';
      notifyListeners();
      rethrow;
    }
  }

  /// Relit l'état serveur ; renvoie l'opération relue (null si le périmètre a changé entre-temps).
  Future<AdminMutationIntent?> inspect(AdminMutationIntent intent) async {
    final scope = api.kitchenScope.revision;
    final receipt = await _read(intent.key);
    if (scope != api.kitchenScope.revision) return null;
    _remember(receipt);
    if (receipt.state == 'CONFIRMED' && intent.state != 'CONFIRMED') {
      error = null;
      notifyListeners();
      api.recoveryVersion.value++;
    }
    return receipt;
  }

  Future<void> recover(AdminMutationIntent intent) async {
    if (api.kitchenScope.selectedId != intent.kitchenId) {
      throw const AdminApiException(
        409,
        'SELECT_KITCHEN',
        'Choisis la cuisine de cette opération.',
      );
    }
    await _single(intent, () => _perform(intent, prepare: false));
    api.recoveryVersion.value++;
    await load();
  }

  Future<void> acknowledge(AdminMutationIntent intent) async {
    final generation = _generation;
    final scope = api.kitchenScope.revision;
    if (api.kitchenScope.selectedId != intent.kitchenId) return;
    await api.post(
      '/admin/mutation-intents/${intent.key}/acknowledge',
      authenticated: true,
      body: {'kitchenId': intent.kitchenId},
    );
    if (generation != _generation || scope != api.kitchenScope.revision) return;
    final hadItem = items.any((item) => item.key == intent.key);
    items = items.where((item) => item.key != intent.key).toList();
    if (hadItem && query.total > 0) query.total--;
    notifyListeners();
  }

  Future<void> abandon(AdminMutationIntent intent) async {
    if (intent.state != 'PREPARED') {
      throw const AdminApiException(
        409,
        'MUTATION_UNKNOWN',
        'Une opération démarrée ne peut pas être abandonnée.',
      );
    }
    final generation = _generation;
    final scope = api.kitchenScope.revision;
    await api.post(
      '/admin/mutation-intents/${intent.key}/abandon',
      authenticated: true,
      body: {'kitchenId': intent.kitchenId},
    );
    if (generation != _generation || scope != api.kitchenScope.revision) return;
    _pending.remove(intent.resourceId);
    await load();
  }

  void reset() {
    _generation++;
    _loadId++;
    items = const [];
    _pending.clear();
    _running.clear();
    query.reset();
    loading = false;
    error = null;
    notifyListeners();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'admin_api.dart';
import 'admin_realtime.dart';
import 'realtime_wire.dart';

/// Authorized socket invalidations plus an independent REST polling safety net.
class AdminLiveSync extends ChangeNotifier {
  AdminLiveSync(
    this.api, {
    this.interval = const Duration(seconds: 60),
    RealtimeWire? Function(Uri)? openRealtime,
  }) {
    realtime = AdminRealtime(
      endpoint: api.realtimeEndpoint,
      onInvalidate: _invalidated,
      open: openRealtime,
    )..addListener(_realtimeChanged);
    api.sessionVersion.addListener(_sessionChanged);
    api.kitchenScope.addListener(_contextChanged);
    api.accessTokenChanges.addListener(_configureRealtime);
  }
  late final AdminRealtime realtime;
  final AdminApiClient api;
  final Duration interval;
  Timer? _timer;
  Future<void>? _flight;
  bool enabled = true, foreground = true, _disposed = false, _again = false;
  int _generation = 0, failures = 0, unread = 0;
  DateTime? syncedAt;
  AdminDashboardSnapshot? dashboard;
  String? error;
  bool get running => _flight != null;
  bool get realtimeConnected => realtime.connected;
  void _realtimeChanged() => notifyListeners();
  void _configureRealtime() => realtime.configure(
    token: api.accessToken,
    kitchenId: api.kitchenScope.selectedId,
    enabled: enabled && foreground && available && api.allows('orders.read'),
  );
  void _invalidated() {
    if (!enabled || !foreground || !available) return;
    if (running) {
      _again = true;
    } else {
      unawaited(refresh());
    }
  }

  bool get available =>
      !_disposed && api.accessToken != null && api.kitchenScope.hasAccess;
  Duration get nextDelay => Duration(
    milliseconds: math.min(
      interval.inMilliseconds * (1 << math.min(failures, 3)),
      interval.inMilliseconds * 5,
    ),
  );
  void _sessionChanged() {
    _generation++;
    _timer?.cancel();
    dashboard = null;
    syncedAt = null;
    unread = 0;
    error = null;
    _again = false;
    _configureRealtime();
    notifyListeners();
  }

  void _contextChanged() {
    _generation++;
    _timer?.cancel();
    dashboard = null;
    syncedAt = null;
    error = null;
    failures = 0;
    _configureRealtime();
    if (enabled && foreground && available) {
      if (running) {
        _again = true;
      } else {
        unawaited(refresh());
      }
    }
    notifyListeners();
  }

  void setEnabled(bool value) {
    enabled = value;
    _timer?.cancel();
    _configureRealtime();
    if (value && foreground && available) unawaited(refresh());
    notifyListeners();
  }

  void setForeground(bool value) {
    if (foreground == value) return;
    foreground = value;
    _timer?.cancel();
    _generation++;
    _configureRealtime();
    if (value && enabled && available) {
      if (running) {
        _again = true;
      } else {
        unawaited(refresh());
      }
    }
    notifyListeners();
  }

  Future<void> refresh() {
    if (!available || !foreground) return Future.value();
    _configureRealtime();
    final current = _flight;
    if (current != null) return current;
    _timer?.cancel();
    final generation = _generation;
    final preset = api.dashboardPeriod.preset;
    late final Future<void> task;
    task =
        Future<void>.microtask(() async {
          AdminDashboardSnapshot? verified;
          try {
            final snapshot =
                api.permissions != null && !api.allows('dashboard.read')
                ? null
                : await api.fetchDashboard(range: api.dashboardPeriod.preset);
            if (_disposed ||
                generation != _generation ||
                preset != api.dashboardPeriod.preset) {
              return;
            }
            verified = snapshot;
            final count = await api.get(
              '/notifications/unread-count',
              authenticated: true,
            );
            if (_disposed ||
                generation != _generation ||
                preset != api.dashboardPeriod.preset) {
              return;
            }
            if (count is! Map<String, dynamic> ||
                count['count'] is! int ||
                (count['count'] as int) < 0) {
              throw const AdminApiException(
                502,
                'INVALID_NOTIFICATIONS',
                'Compteur de notifications invalide.',
              );
            }
            dashboard = snapshot;
            unread = count['count'] as int;
            syncedAt = DateTime.now();
            failures = 0;
            error = null;
          } catch (exception) {
            if (!_disposed &&
                generation == _generation &&
                preset == api.dashboardPeriod.preset) {
              if (verified != null) {
                dashboard = verified;
                syncedAt = DateTime.now();
              }
              failures++;
              error = exception is AdminApiException
                  ? exception.message
                  : 'Actualisation indisponible.';
            }
          }
        }).whenComplete(() {
          if (identical(_flight, task)) _flight = null;
          if (_disposed) return;
          notifyListeners();
          if (_again && enabled && foreground && available) {
            _again = false;
            unawaited(refresh());
          } else if (enabled && foreground && available) {
            _timer = Timer(nextDelay, () => unawaited(refresh()));
          }
        });
    _flight = task;
    notifyListeners();
    return task;
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    api.sessionVersion.removeListener(_sessionChanged);
    api.kitchenScope.removeListener(_contextChanged);
    api.accessTokenChanges.removeListener(_configureRealtime);
    realtime.removeListener(_realtimeChanged);
    realtime.dispose();
    super.dispose();
  }
}

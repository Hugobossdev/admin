import 'package:flutter/foundation.dart';

class AdminDashboardKitchen {
  const AdminDashboardKitchen({
    required this.id,
    required this.name,
    this.active = true,
  });
  final String id;
  final String name;
  final bool active;

  factory AdminDashboardKitchen.fromJson(Map<String, dynamic> json) =>
      AdminDashboardKitchen(
        id: json['id'] is String ? json['id'] as String : '',
        active: json['active'] != false,
        name: json['name'] is String ? json['name'] as String : 'Cuisine',
      );
}

/// Selection is an operational context, never a substitute for server authorization.
class AdminKitchenScope extends ChangeNotifier {
  List<AdminDashboardKitchen> _kitchens = const [];
  List<AdminDashboardKitchen> get kitchens => _kitchens;
  String? _selectedId;
  String? get selectedId => _selectedId;
  bool configured = false;
  bool _globalAllowed = false;
  bool get globalAllowed => _globalAllowed && _kitchens.isNotEmpty;
  int _revision = 0;
  int get revision => _revision;
  bool get hasAccess => configured && _kitchens.isNotEmpty;
  bool get canMutate => !configured || (hasAccess && _selectedId != null);

  void configure(
    List<AdminDashboardKitchen> available, {
    required String role,
    String? staffKitchenId,
  }) {
    final isAdmin = role == 'ADMIN';
    _globalAllowed = isAdmin;
    _kitchens = List.unmodifiable(
      available.where(
        (kitchen) =>
            kitchen.id.isNotEmpty &&
            (isAdmin ||
                (role == 'STAFF' &&
                    staffKitchenId != null &&
                    kitchen.id == staffKitchenId)),
      ),
    );
    _kitchens = List.unmodifiable(
      {for (final kitchen in _kitchens) kitchen.id: kitchen}.values,
    );
    _selectedId = _kitchens.any((k) => k.id == _lastChosenId)
        ? _lastChosenId
        : _defaultId;
    configured = true;
    _revision++;
    notifyListeners();
  }

  void reconcile(List<AdminDashboardKitchen> available) {
    // STAFF receives only its server-authorized assignment; ADMIN may discover new kitchens.
    final allowed = _globalAllowed
        ? available
        : available
              .where((k) => _kitchens.any((old) => old.id == k.id))
              .toList();
    _kitchens = List.unmodifiable(
      {for (final kitchen in allowed) kitchen.id: kitchen}.values,
    );
    if (_selectedId != null && !_kitchens.any((k) => k.id == _selectedId)) {
      _selectedId = _defaultId;
    } else if (_selectedId == null && !_globalAllowed && _kitchens.isNotEmpty) {
      _selectedId = _kitchens.first.id;
    }
    _revision++;
    notifyListeners();
  }

  // shortcut: retenue tant que l'application reste ouverte, à enregistrer sur l'appareil si un rechargement doit la garder.
  String? _lastChosenId;

  /// Never a guess between several kitchens: an ADMIN starts from the global view.
  String? get _defaultId =>
      _kitchens.isEmpty || (_globalAllowed && _kitchens.length > 1)
      ? null
      : _kitchens.first.id;

  /// Name shown next to an order; null when the order names no kitchen.
  String? nameOf(String? kitchenId) {
    if (kitchenId == null || kitchenId.isEmpty) return null;
    for (final kitchen in _kitchens) {
      if (kitchen.id == kitchenId) return kitchen.name;
    }
    return 'Cuisine inconnue';
  }

  void select(String? id) {
    if (!hasAccess ||
        (id == null && !globalAllowed) ||
        (id != null && !_kitchens.any((kitchen) => kitchen.id == id))) {
      throw StateError('Cuisine non autorisée.');
    }
    _lastChosenId = id;
    if (_selectedId == id) return;
    _selectedId = id;
    _revision++;
    notifyListeners();
  }

  void reset() {
    _kitchens = const [];
    _selectedId = null;
    configured = false;
    _globalAllowed = false;
    _revision++;
    notifyListeners();
  }
}

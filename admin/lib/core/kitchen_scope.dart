import 'package:flutter/foundation.dart';

class AdminDashboardKitchen {
  const AdminDashboardKitchen({required this.id, required this.name});
  final String id;
  final String name;

  factory AdminDashboardKitchen.fromJson(Map<String, dynamic> json) =>
      AdminDashboardKitchen(
        id: json['id'] is String ? json['id'] as String : '',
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
    _selectedId = _kitchens.isEmpty ? null : _kitchens.first.id;
    configured = true;
    _revision++;
    notifyListeners();
  }

  void select(String? id) {
    if (!hasAccess ||
        (id == null && !globalAllowed) ||
        (id != null && !_kitchens.any((kitchen) => kitchen.id == id))) {
      throw StateError('Cuisine non autorisée.');
    }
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

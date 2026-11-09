import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const adminPaths = [
  'dashboard',
  'orders',
  'production',
  'catalog',
  'builder',
  'inventory',
  'kitchens',
  'dispatch',
  'drivers',
  'finance',
  'customers',
  'marketing',
  'staff',
  'reports',
  'audit',
  'assistant',
  'settings',
  'support',
  'cake-quotes',
  'system',
  'stocktake',
  'express',
];
const _recordPages = {1, 7, 8, 10, 11, 17, 18};
final _uuid = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

/// URLs contain identifiers only. The API remains the authorization boundary.
class AdminLocation {
  const AdminLocation({
    this.page = 0,
    this.id,
    this.kitchen,
    this.valid = true,
    this.landing = false,
  });
  final int page;
  final String? id, kitchen;
  final bool valid, landing;

  factory AdminLocation.parse(Uri uri) {
    try {
      if (uri.hasAuthority || uri.hasScheme || uri.fragment.isNotEmpty) {
        return const AdminLocation(valid: false);
      }
      final parts = uri.pathSegments.where((p) => p.isNotEmpty).toList();
      if (parts.isEmpty && uri.query.isEmpty) {
        return const AdminLocation(landing: true);
      }
      final page = parts.isEmpty ? -1 : adminPaths.indexOf(parts.first);
      final kitchen = uri.queryParameters['kitchen'];
      if (uri.hasAuthority ||
          uri.hasScheme ||
          uri.fragment.isNotEmpty ||
          page < 0 ||
          parts.length > 2 ||
          uri.queryParametersAll.entries.any(
            (e) => e.key != 'kitchen' || e.value.length != 1,
          ) ||
          (kitchen != null && kitchen != 'all' && !_uuid.hasMatch(kitchen)) ||
          (parts.length == 2 &&
              (!_recordPages.contains(page) || !_uuid.hasMatch(parts[1])))) {
        return const AdminLocation(valid: false);
      }
      return AdminLocation(
        page: page,
        id: parts.length == 2 ? parts[1] : null,
        kitchen: kitchen,
      );
    } on FormatException {
      return const AdminLocation(valid: false);
    }
  }
  Uri get uri => landing
      ? Uri(path: '/')
      : valid
      ? Uri(
          path: '/${adminPaths[page]}${id == null ? '' : '/$id'}',
          queryParameters: kitchen == null ? null : {'kitchen': kitchen!},
        )
      : Uri(path: '/unavailable');
}

class AdminRouteParser extends RouteInformationParser<AdminLocation> {
  const AdminRouteParser();
  @override
  Future<AdminLocation> parseRouteInformation(
    RouteInformation routeInformation,
  ) async => AdminLocation.parse(routeInformation.uri);
  @override
  RouteInformation restoreRouteInformation(AdminLocation configuration) =>
      RouteInformation(uri: configuration.uri);
}

class AdminNavigation extends RouterDelegate<AdminLocation>
    with ChangeNotifier, PopNavigatorRouterDelegateMixin<AdminLocation> {
  AdminNavigation({required this.builder});
  final WidgetBuilder builder;
  @override
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  AdminLocation location = const AdminLocation(landing: true);
  @override
  AdminLocation get currentConfiguration => location;
  void go(AdminLocation next) {
    if (next.uri == location.uri) return;
    location = next;
    notifyListeners();
  }

  @override
  Future<void> setNewRoutePath(AdminLocation configuration) async =>
      go(configuration);
  @override
  Future<bool> popRoute() async {
    if (await navigatorKey.currentState?.maybePop() == true) return true;
    if (location.id != null) {
      go(AdminLocation(page: location.page, kitchen: location.kitchen));
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => AdminNavigationScope(
    navigation: this,
    child: Navigator(
      key: navigatorKey,
      pages: [
        MaterialPage<void>(
          key: const ValueKey('admin-session'),
          child: Builder(builder: builder),
        ),
      ],
      onDidRemovePage: (_) {},
    ),
  );
}

class AdminNavigationScope extends InheritedNotifier<AdminNavigation> {
  const AdminNavigationScope({
    super.key,
    required AdminNavigation navigation,
    required super.child,
  }) : super(notifier: navigation);
  static AdminNavigation? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<AdminNavigationScope>()
      ?.notifier;
  static AdminNavigation? read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AdminNavigationScope>()?.notifier;
  static bool open(
    BuildContext context,
    int page, {
    String? id,
    String? kitchen,
  }) {
    final navigation = read(context);
    if (navigation == null) return false;
    Router.navigate(
      context,
      () => navigation.go(AdminLocation(page: page, id: id, kitchen: kitchen)),
    );
    return true;
  }
}

class CopyAdminLink extends StatelessWidget {
  const CopyAdminLink({super.key, this.location});
  final AdminLocation? location;
  @override
  Widget build(BuildContext context) {
    final navigation = AdminNavigationScope.of(context);
    if (navigation == null) return const SizedBox.shrink();
    return IconButton(
      tooltip: 'Copier le lien vers ce dossier ou module',
      icon: const Icon(Icons.link),
      onPressed: () async {
        final target = location ?? navigation.location;
        final url = Uri.base.replace(fragment: target.uri.toString());
        try {
          await Clipboard.setData(ClipboardData(text: url.toString()));
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Lien copié. La connexion et les permissions restent nécessaires.',
                ),
              ),
            );
          }
        } catch (_) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Copie indisponible. Copie l’adresse du navigateur.',
                ),
              ),
            );
          }
        }
      },
    );
  }
}

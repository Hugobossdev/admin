import 'package:flutter/material.dart';

class NavEntry {
  const NavEntry(this.label, this.icon, this.page);
  final String label;
  final IconData icon;
  final int page;
}

/// Groupe métier de la sidebar. Les numéros de page restent ceux de
/// `adminPaths` : seul le regroupement visuel change.
class NavSection {
  const NavSection(this.title, this.entries);
  final String title;
  final List<NavEntry> entries;
}

const adminNavSections = <NavSection>[
  NavSection('Pilotage', [
    NavEntry('Tableau de bord', Icons.dashboard_outlined, 0),
    NavEntry('Rapports', Icons.bar_chart_outlined, 13),
    NavEntry('Supervision EXPRESS', Icons.local_shipping_outlined, 21),
  ]),
  NavSection('Opérations', [
    NavEntry('Commandes', Icons.shopping_bag_outlined, 1),
    NavEntry('Poste de cuisine', Icons.soup_kitchen_outlined, 2),
    NavEntry('Devis gâteau', Icons.cake_outlined, 18),
    NavEntry('Assistance', Icons.support_agent_outlined, 17),
  ]),
  NavSection('Catalogue & stocks', [
    NavEntry('Catalogue', Icons.restaurant_menu_outlined, 3),
    NavEntry('Food Builder', Icons.tune_outlined, 4),
    NavEntry('Stocks & recettes', Icons.inventory_2_outlined, 5),
    NavEntry('Inventaire', Icons.fact_check_outlined, 20),
  ]),
  NavSection('Logistique', [
    NavEntry('Dispatch', Icons.route_outlined, 7),
    NavEntry('Livreurs', Icons.delivery_dining_outlined, 8),
    NavEntry('Cuisines & réseau', Icons.storefront_outlined, 6),
  ]),
  NavSection('Clients & croissance', [
    NavEntry('Clients', Icons.people_outline, 10),
    NavEntry('Marketing', Icons.campaign_outlined, 11),
  ]),
  NavSection('Finance', [
    NavEntry('Finances', Icons.account_balance_wallet_outlined, 9),
  ]),
  NavSection('Administration', [
    NavEntry('Personnel', Icons.badge_outlined, 12),
    NavEntry('Audit & sécurité', Icons.policy_outlined, 14),
    NavEntry('Supervision API', Icons.monitor_heart_outlined, 19),
    NavEntry('Paramètres', Icons.settings_outlined, 16),
    NavEntry('Assistant IA', Icons.auto_awesome_outlined, 15),
  ]),
];

NavSection? sectionOf(int page) {
  for (final section in adminNavSections) {
    if (section.entries.any((e) => e.page == page)) return section;
  }
  return null;
}

NavEntry? navEntryOf(int page) {
  for (final section in adminNavSections) {
    for (final entry in section.entries) {
      if (entry.page == page) return entry;
    }
  }
  return null;
}

import 'features/express/express_supervision_page.dart';
import 'features/inventory/inventory_page.dart';
import 'features/shell/text_prompt_dialog.dart';
import 'features/settings/business_settings_page.dart';
import 'features/system/system_page.dart';
import 'features/orders/cake_quotes_panel.dart';
import 'core/admin_navigation.dart';
import 'features/shell/linked_record.dart';
import 'features/orders/catalog_advanced.dart';
import 'features/orders/record_history.dart';
import 'features/reports/reports_page.dart';
import 'features/shell/inventory_forms.dart';
import 'features/finance/payouts_panel.dart';
import 'features/dispatch/dispatch_detail.dart';

import 'dart:async';

import 'core/kitchen_realtime.dart';
import 'features/production/ticket_detail.dart';
import 'features/identity/enrollment.dart';

import 'package:flutter/material.dart';

import 'core/admin_api.dart';
import 'core/app_environment.dart';
import 'core/live_sync.dart';
import 'features/shell/live_panels.dart';
import 'features/orders/preparation_details.dart';
import 'features/shell/kitchen_selector.dart';
import 'features/shell/pagination_bar.dart';
import 'features/shell/mutation_recovery.dart';
import 'features/shell/operations_page.dart';
import 'core/operations_api.dart';
import 'features/orders/catalog_configuration.dart';
import 'features/orders/catalog_preparation.dart';
import 'features/orders/catalog_editor.dart';

void main() => runApp(const MiadounouAdminApp());

String reportSync(DateTime? date) => date == null
    ? 'Synchronisation non fournie'
    : 'Calcul serveur : ${date.toUtc().toString().substring(0, 19)} UTC';

String refundStatusLabel(String status) =>
    const {
      'PENDING': 'En attente',
      'PROCESSING': 'En cours',
      'MANUAL_REQUIRED': 'À exécuter et confirmer',
      'SUCCEEDED': 'Remboursé',
      'FAILED': 'Échec',
      'CANCELED': 'Annulé',
    }[status] ??
    status;

String formatXof(num amount) {
  final raw = amount.round().toString();
  return '${raw.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ' ')} F';
}

int _intValue(dynamic value) =>
    value is num ? value.round() : int.tryParse('$value') ?? 0;

String _initials(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty);
  final values = parts.toList(growable: false);
  if (values.isEmpty) return 'AD';
  if (values.length == 1) return values.first.substring(0, 1).toUpperCase();
  return '${values.first.substring(0, 1)}${values.last.substring(0, 1)}'
      .toUpperCase();
}

ThemeData adminTheme() => ThemeData(
  useMaterial3: true,
  scaffoldBackgroundColor: const Color(0xFFF7F8FA),
  colorScheme: ColorScheme.fromSeed(
    seedColor: const Color(0xFFF45D3B),
    brightness: Brightness.light,
  ),
  fontFamily: 'Manrope',
  cardTheme: CardThemeData(
    elevation: 0,
    margin: EdgeInsets.zero,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: Colors.white,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide.none,
    ),
  ),
);

class MiadounouAdminApp extends StatefulWidget {
  const MiadounouAdminApp({super.key, this.demo = false});

  final bool demo;

  @override
  State<MiadounouAdminApp> createState() => _MiadounouAdminAppState();
}

class _MiadounouAdminAppState extends State<MiadounouAdminApp> {
  final store = AdminStore();
  late final navigation = AdminNavigation(
    builder: (_) => widget.demo
        ? AdminShell(store: store, demoMode: true)
        : AppEnvironment.apiConfigured
        ? const AdminAuthGate()
        : const Scaffold(
            body: Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Configuration de connexion manquante. Renseigne API_BASE_URL dans .env et relance avec --dart-define-from-file=.env.',
                ),
              ),
            ),
          ),
  );
  @override
  void dispose() {
    navigation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      routerDelegate: navigation,
      routeInformationParser: const AdminRouteParser(),
      title: 'MIADOUNOU Admin',
      debugShowCheckedModeBanner: false,
      theme: adminTheme(),
    );
  }
}

class AdminAuthGate extends StatefulWidget {
  const AdminAuthGate({super.key});

  static const apiBaseUrl = AppEnvironment.apiBaseUrl;

  @override
  State<AdminAuthGate> createState() => _AdminAuthGateState();
}

class _AdminAuthGateState extends State<AdminAuthGate> {
  final store = AdminStore();
  late final AdminSessionController session;

  @override
  void initState() {
    super.initState();
    session = AdminSessionController(
      AdminApiClient(baseUrl: AdminAuthGate.apiBaseUrl),
    );
  }

  @override
  void dispose() {
    session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: session,
    builder: (context, _) {
      if (session.state == AdminSessionState.authenticated) {
        return AdminShell(
          store: store,
          dashboard: session.dashboard,
          user: session.user,
          api: session.api,
          demoMode: false,
          onSignOut: session.signOut,
        );
      }
      if (session.state == AdminSessionState.signingIn) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      return AdminLoginPage(
        error: session.error,
        onSubmit: session.signIn,
        onEnroll: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => AdminEnrollmentPage(api: session.api),
          ),
        ),
      );
    },
  );
}

class AdminLoginPage extends StatefulWidget {
  const AdminLoginPage({
    required this.onSubmit,
    this.error,
    this.onEnroll,
    super.key,
  });

  final VoidCallback? onEnroll;

  final Future<void> Function({
    required String email,
    required String password,
    required String totp,
  })
  onSubmit;
  final String? error;

  @override
  State<AdminLoginPage> createState() => _AdminLoginPageState();
}

class _AdminLoginPageState extends State<AdminLoginPage> {
  final email = TextEditingController();
  final password = TextEditingController();
  final totp = TextEditingController();
  bool submitting = false;
  String? validationError;

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    totp.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (submitting) return;
    final validEmail = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
        .hasMatch(email.text.trim());
    final message = !validEmail
        ? 'Saisis une adresse email valide.'
        : password.text.isEmpty
        ? 'Saisis ton mot de passe.'
        : !RegExp(r'^\d{6}$').hasMatch(totp.text.trim())
        ? 'Saisis le code à 6 chiffres de ton application d’authentification.'
        : null;
    setState(() => validationError = message);
    if (message != null) return;
    setState(() => submitting = true);
    await widget.onSubmit(
      email: email.text.trim(),
      password: password.text,
      totp: totp.text.trim(),
    );
    if (mounted) setState(() => submitting = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF7F8FA),
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Card(
              margin: const EdgeInsets.all(24),
              child: Padding(
                padding: const EdgeInsets.all(30),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const CircleAvatar(
                      radius: 26,
                      backgroundColor: Color(0xFFF45D3B),
                      child: Icon(Icons.auto_awesome, color: Colors.white),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'MIADOUNOU ADMIN',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Connexion sécurisée au Core API',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 24),
                    if (validationError != null || widget.error != null) ...[
                      ErrorState(
                        title: 'Connexion impossible',
                        detail: validationError ?? widget.error!,
                      ),
                      const SizedBox(height: 16),
                    ],
                    TextField(
                      controller: email,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'Email administrateur',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: password,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Mot de passe',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: totp,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _submit(),
                      decoration: const InputDecoration(
                        labelText: 'Code TOTP',
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: submitting ? null : _submit,
                      child: Text(submitting ? 'Connexion…' : 'Se connecter'),
                    ),
                    if (widget.onEnroll != null)
                      TextButton(
                        onPressed: submitting ? null : widget.onEnroll,
                        child: const Text('Activer mon accès'),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

enum OrderStatus {
  newOrder,
  preparing,
  ready,
  delivering,
  delivered,
  cancelled,
}

extension OrderStatusLabels on OrderStatus {
  String get label => switch (this) {
    OrderStatus.newOrder => 'Nouvelle',
    OrderStatus.preparing => 'En préparation',
    OrderStatus.ready => 'Prête',
    OrderStatus.delivering => 'En livraison',
    OrderStatus.delivered => 'Livrée',
    OrderStatus.cancelled => 'Annulée',
  };

  Color get color => switch (this) {
    OrderStatus.newOrder => const Color(0xFF6D5CE7),
    OrderStatus.preparing => const Color(0xFFF59E0B),
    OrderStatus.ready => const Color(0xFF16865D),
    OrderStatus.delivering => const Color(0xFF2583D8),
    OrderStatus.delivered => const Color(0xFF667085),
    OrderStatus.cancelled => const Color(0xFFD94A55),
  };
}

enum PaymentStatus { pending, confirmed, failed, refunded }

extension PaymentStatusLabels on PaymentStatus {
  String get label => switch (this) {
    PaymentStatus.pending => 'En attente',
    PaymentStatus.confirmed => 'Confirmé',
    PaymentStatus.failed => 'Échoué',
    PaymentStatus.refunded => 'Remboursé',
  };

  Color get color => switch (this) {
    PaymentStatus.pending => const Color(0xFFEAA238),
    PaymentStatus.confirmed => const Color(0xFF16865D),
    PaymentStatus.failed => const Color(0xFFD94A55),
    PaymentStatus.refunded => const Color(0xFF667085),
  };
}

enum ProductionStage { newOrder, queued, preparing, ready, issue }

extension ProductionStageLabels on ProductionStage {
  String get label => switch (this) {
    ProductionStage.newOrder => 'Nouvelles commandes',
    ProductionStage.queued => 'À préparer',
    ProductionStage.preparing => 'En préparation',
    ProductionStage.ready => 'Prêtes',
    ProductionStage.issue => 'Problèmes',
  };

  Color get color => switch (this) {
    ProductionStage.newOrder => const Color(0xFF6D5CE7),
    ProductionStage.queued => const Color(0xFF2583D8),
    ProductionStage.preparing => const Color(0xFFEAA238),
    ProductionStage.ready => const Color(0xFF16865D),
    ProductionStage.issue => const Color(0xFFD94A55),
  };
}

class AdminOrderEvent {
  const AdminOrderEvent({
    required this.label,
    required this.detail,
    required this.time,
  });
  final String label;
  final String detail;
  final String time;
}

class AdminOrder {
  AdminOrder({
    required this.id,
    required this.customer,
    required this.items,
    required this.total,
    required this.time,
    required this.status,
    required this.zone,
    this.customization = 'Configuration standard',
    this.allergens = const [],
    this.paymentStatus = PaymentStatus.confirmed,
    this.productionStage = ProductionStage.queued,
    this.driver,
    List<AdminOrderEvent>? history,
  }) : history = history ?? [];
  final String id;
  final String customer;
  final String items;
  final double total;
  final String time;
  final String zone;
  final String customization;
  final List<String> allergens;
  final PaymentStatus paymentStatus;
  ProductionStage productionStage;
  String? driver;
  final List<AdminOrderEvent> history;
  OrderStatus status;
}

class AdminProduct {
  AdminProduct({
    required this.name,
    required this.category,
    required this.price,
    required this.description,
    this.available = true,
  });
  String name;
  String category;
  double price;
  String description;
  bool available;
}

class AdminIngredient {
  AdminIngredient({
    required this.name,
    required this.unit,
    required this.quantity,
    required this.minimum,
  });
  final String name;
  final String unit;
  double quantity;
  final double minimum;
}

class AdminOptionChoice {
  AdminOptionChoice({
    required this.name,
    required this.price,
    this.available = true,
    this.incompatibleWith = '',
  });
  final String name;
  int price;
  bool available;
  String incompatibleWith;
}

class AdminOptionGroup {
  AdminOptionGroup({
    required this.name,
    required this.required,
    required this.minimum,
    required this.maximum,
    required this.options,
    this.available = true,
  });
  final String name;
  bool required;
  int minimum;
  int maximum;
  bool available;
  final List<AdminOptionChoice> options;
}

class AdminRecipeLine {
  const AdminRecipeLine({
    required this.ingredient,
    required this.quantity,
    required this.unit,
  });
  final String ingredient;
  final double quantity;
  final String unit;
}

class AdminRecipe {
  AdminRecipe({
    required this.name,
    required this.product,
    required this.preparationTime,
    required this.cost,
    required this.lines,
    this.active = true,
  });
  final String name;
  final String product;
  final int preparationTime;
  final int cost;
  final List<AdminRecipeLine> lines;
  bool active;
}

class AdminStockMovement {
  const AdminStockMovement({
    required this.ingredient,
    required this.type,
    required this.quantity,
    required this.unit,
    required this.reason,
    required this.time,
  });
  final String ingredient;
  final String type;
  final double quantity;
  final String unit;
  final String reason;
  final String time;
}

enum FinanceOperationStatus { pending, confirmed, paid, refunded }

extension FinanceOperationStatusLabels on FinanceOperationStatus {
  String get label => switch (this) {
    FinanceOperationStatus.pending => 'À traiter',
    FinanceOperationStatus.confirmed => 'Confirmée',
    FinanceOperationStatus.paid => 'Effectuée',
    FinanceOperationStatus.refunded => 'Remboursée',
  };

  Color get color => switch (this) {
    FinanceOperationStatus.pending => const Color(0xFFEAA238),
    FinanceOperationStatus.confirmed => const Color(0xFF16865D),
    FinanceOperationStatus.paid => const Color(0xFF2583D8),
    FinanceOperationStatus.refunded => const Color(0xFF667085),
  };
}

class AdminTransaction {
  AdminTransaction({
    required this.reference,
    required this.type,
    required this.label,
    required this.detail,
    required this.amount,
    required this.time,
    required this.status,
  });
  final String reference;
  final String type;
  final String label;
  final String detail;
  final int amount;
  final String time;
  FinanceOperationStatus status;
}

class AdminCustomer {
  AdminCustomer({
    required this.name,
    required this.email,
    required this.city,
    required this.orders,
    required this.totalSpent,
    required this.segment,
    required this.lastActivity,
    this.marketingOptIn = true,
    this.followUp = false,
  });
  final String name;
  final String email;
  final String city;
  final int orders;
  final int totalSpent;
  final String segment;
  final String lastActivity;
  final bool marketingOptIn;
  bool followUp;
}

class AdminCampaign {
  AdminCampaign({
    required this.name,
    required this.channel,
    required this.audience,
    required this.status,
    required this.reach,
    required this.openRate,
    required this.conversions,
  });
  final String name;
  final String channel;
  final String audience;
  String status;
  final int reach;
  final double openRate;
  final int conversions;
}

class AdminStaffMember {
  AdminStaffMember({
    required this.name,
    required this.initials,
    required this.role,
    required this.scope,
    required this.status,
  });
  final String name;
  final String initials;
  final String role;
  final String scope;
  String status;
}

enum AuditSeverity { info, warning, critical }

class AdminAuditEvent {
  const AdminAuditEvent({
    required this.action,
    required this.actor,
    required this.scope,
    required this.detail,
    required this.time,
    required this.severity,
  });
  final String action;
  final String actor;
  final String scope;
  final String detail;
  final String time;
  final AuditSeverity severity;
}

class AdminKitchen {
  AdminKitchen({
    required this.name,
    required this.city,
    required this.orders,
    required this.revenue,
    this.open = true,
  });
  final String name;
  final String city;
  int orders;
  double revenue;
  bool open;
}

class AdminDriver {
  AdminDriver({
    required this.name,
    required this.initials,
    required this.status,
    required this.deliveries,
    required this.rating,
    this.vehicle = 'Moto · non renseignée',
    this.phone = '',
    this.documentsVerified = true,
    this.earnings = 0,
  });
  final String name;
  final String initials;
  String status;
  int deliveries;
  final double rating;
  final String vehicle;
  final String phone;
  bool documentsVerified;
  int earnings;
}

class AdminStore extends ChangeNotifier {
  final orders = <AdminOrder>[
    AdminOrder(
      id: '#MD-2048',
      customer: 'Afi Kossi',
      items: 'Poulet braisé · Attiéké',
      total: 8600,
      time: 'Il y a 4 min',
      status: OrderStatus.newOrder,
      zone: 'Bè-Klikamé',
      customization: 'Sauce piment doux · sans oignon',
      allergens: ['Arachides'],
      productionStage: ProductionStage.newOrder,
      history: [
        const AdminOrderEvent(
          label: 'Commande reçue',
          detail: 'Paiement confirmé · transmise à la cuisine',
          time: 'Il y a 4 min',
        ),
      ],
    ),
    AdminOrder(
      id: '#MD-2047',
      customer: 'Koffi Mensah',
      items: 'Burger Miam · Frites',
      total: 7200,
      time: 'Il y a 9 min',
      status: OrderStatus.preparing,
      zone: 'Tokoin',
      customization: 'Double fromage · sauce maison',
      productionStage: ProductionStage.preparing,
      history: [
        const AdminOrderEvent(
          label: 'Préparation démarrée',
          detail: 'Poste chaud · K. Amouzou',
          time: 'Il y a 6 min',
        ),
        const AdminOrderEvent(
          label: 'Commande reçue',
          detail: 'Paiement confirmé',
          time: 'Il y a 9 min',
        ),
      ],
    ),
    AdminOrder(
      id: '#MD-2046',
      customer: 'Ama Lawson',
      items: 'Salade fraîcheur · Jus',
      total: 5500,
      time: 'Il y a 13 min',
      status: OrderStatus.ready,
      zone: 'Agoè',
      productionStage: ProductionStage.ready,
      history: [
        const AdminOrderEvent(
          label: 'Contrôle qualité validé',
          detail: 'Commande disponible pour le dispatch',
          time: 'Il y a 2 min',
        ),
      ],
    ),
    AdminOrder(
      id: '#MD-2045',
      customer: 'Kodjo Dodzi',
      items: 'Pizza Reine · Coca',
      total: 10500,
      time: 'Il y a 20 min',
      status: OrderStatus.delivering,
      zone: 'Adidogomé',
      productionStage: ProductionStage.ready,
      driver: 'Mawuli Mensah',
    ),
    AdminOrder(
      id: '#MD-2044',
      customer: 'Mawusi Afi',
      items: 'Wrap poulet · Eau',
      total: 4800,
      time: 'Il y a 31 min',
      status: OrderStatus.delivered,
      zone: 'Hédzranawoé',
      productionStage: ProductionStage.ready,
      driver: 'Kossi Amouzou',
    ),
    AdminOrder(
      id: '#MD-2043',
      customer: 'Sena Koudjo',
      items: 'Bowl végétal · Jus bissap',
      total: 6400,
      time: 'Il y a 35 min',
      status: OrderStatus.preparing,
      zone: 'Nyékonakpoè',
      customization: 'Sans arachides · sauce à part',
      allergens: ['Sésame'],
      productionStage: ProductionStage.issue,
      history: [
        const AdminOrderEvent(
          label: 'Problème signalé',
          detail: 'Ingrédient à remplacer avant préparation',
          time: 'Il y a 3 min',
        ),
      ],
    ),
  ];

  final products = <AdminProduct>[
    AdminProduct(
      name: 'Poulet braisé MIADOUNOU',
      category: 'Plats locaux',
      price: 6500,
      description: 'Poulet mariné, braisé à la flamme, servi avec attiéké.',
    ),
    AdminProduct(
      name: 'Burger Miam',
      category: 'Burgers',
      price: 5200,
      description: 'Steak de bœuf, cheddar, salade et sauce maison.',
    ),
    AdminProduct(
      name: 'Pizza Reine',
      category: 'Pizzas',
      price: 8500,
      description: 'Tomate, mozzarella, jambon et champignons.',
    ),
    AdminProduct(
      name: 'Jus de gingembre',
      category: 'Boissons',
      price: 1500,
      description: 'Jus frais de gingembre et citron.',
    ),
  ];

  final ingredients = <AdminIngredient>[
    AdminIngredient(
      name: 'Poulet entier',
      unit: 'pièces',
      quantity: 18,
      minimum: 12,
    ),
    AdminIngredient(name: 'Riz parfumé', unit: 'kg', quantity: 42, minimum: 20),
    AdminIngredient(
      name: 'Gingembre frais',
      unit: 'kg',
      quantity: 3.4,
      minimum: 5,
    ),
    AdminIngredient(name: 'Mozzarella', unit: 'kg', quantity: 9, minimum: 6),
    AdminIngredient(
      name: 'Emballages repas',
      unit: 'unités',
      quantity: 126,
      minimum: 80,
    ),
  ];

  final optionGroups = <AdminOptionGroup>[
    AdminOptionGroup(
      name: 'Base',
      required: true,
      minimum: 1,
      maximum: 1,
      options: [
        AdminOptionChoice(name: 'Riz parfumé', price: 0),
        AdminOptionChoice(name: 'Attiéké', price: 0),
        AdminOptionChoice(name: 'Frites maison', price: 500),
      ],
    ),
    AdminOptionGroup(
      name: 'Protéines',
      required: true,
      minimum: 1,
      maximum: 2,
      options: [
        AdminOptionChoice(name: 'Poulet braisé', price: 0),
        AdminOptionChoice(name: 'Bœuf mariné', price: 1500),
        AdminOptionChoice(
          name: 'Poisson grillé',
          price: 1800,
          incompatibleWith: 'Bœuf mariné',
        ),
      ],
    ),
    AdminOptionGroup(
      name: 'Sauces',
      required: false,
      minimum: 0,
      maximum: 2,
      options: [
        AdminOptionChoice(name: 'Sauce maison', price: 0),
        AdminOptionChoice(name: 'Piment doux', price: 300),
        AdminOptionChoice(name: 'Sauce arachide', price: 500),
      ],
    ),
    AdminOptionGroup(
      name: 'Suppléments',
      required: false,
      minimum: 0,
      maximum: 3,
      options: [
        AdminOptionChoice(name: 'Œuf', price: 500),
        AdminOptionChoice(name: 'Avocat', price: 800),
        AdminOptionChoice(name: 'Fromage', price: 700),
      ],
    ),
  ];

  final recipes = <AdminRecipe>[
    AdminRecipe(
      name: 'Poulet braisé · portion standard',
      product: 'Poulet braisé MIADOUNOU',
      preparationTime: 18,
      cost: 2800,
      lines: const [
        AdminRecipeLine(
          ingredient: 'Poulet entier',
          quantity: .25,
          unit: 'pièces',
        ),
        AdminRecipeLine(ingredient: 'Riz parfumé', quantity: .18, unit: 'kg'),
        AdminRecipeLine(
          ingredient: 'Emballages repas',
          quantity: 1,
          unit: 'unités',
        ),
      ],
    ),
    AdminRecipe(
      name: 'Jus de gingembre · bouteille 33 cl',
      product: 'Jus de gingembre',
      preparationTime: 6,
      cost: 420,
      lines: const [
        AdminRecipeLine(
          ingredient: 'Gingembre frais',
          quantity: .08,
          unit: 'kg',
        ),
        AdminRecipeLine(
          ingredient: 'Emballages repas',
          quantity: 1,
          unit: 'unités',
        ),
      ],
    ),
    AdminRecipe(
      name: 'Pizza Reine · diamètre 30 cm',
      product: 'Pizza Reine',
      preparationTime: 22,
      cost: 3900,
      active: true,
      lines: const [
        AdminRecipeLine(ingredient: 'Mozzarella', quantity: .12, unit: 'kg'),
        AdminRecipeLine(
          ingredient: 'Emballages repas',
          quantity: 1,
          unit: 'unités',
        ),
      ],
    ),
  ];

  final stockMovements = <AdminStockMovement>[
    const AdminStockMovement(
      ingredient: 'Gingembre frais',
      type: 'Sortie',
      quantity: .08,
      unit: 'kg',
      reason: 'Préparation jus de gingembre',
      time: 'Il y a 12 min',
    ),
    const AdminStockMovement(
      ingredient: 'Poulet entier',
      type: 'Réception',
      quantity: 24,
      unit: 'pièces',
      reason: 'Fournisseur Volaille Togo',
      time: 'Aujourd’hui · 07:40',
    ),
  ];

  final kitchens = <AdminKitchen>[
    AdminKitchen(
      name: 'MIADOUNOU Lomé Centre',
      city: 'Lomé · Tokoin',
      orders: 86,
      revenue: 1284000,
    ),
    AdminKitchen(
      name: 'MIADOUNOU Agoè',
      city: 'Lomé · Agoè',
      orders: 54,
      revenue: 806500,
    ),
    AdminKitchen(
      name: 'MIADOUNOU Cotonou',
      city: 'Cotonou · Haie Vive',
      orders: 41,
      revenue: 642800,
      open: false,
    ),
  ];

  final drivers = <AdminDriver>[
    AdminDriver(
      name: 'Kossi Amouzou',
      initials: 'KA',
      status: 'En ligne',
      deliveries: 18,
      rating: 4.9,
      vehicle: 'Moto · 2498 AB',
      phone: '+228 90 11 24 80',
      earnings: 68400,
    ),
    AdminDriver(
      name: 'Mawuli Mensah',
      initials: 'MM',
      status: 'En course',
      deliveries: 14,
      rating: 4.8,
      vehicle: 'Moto · 7712 CD',
      phone: '+228 91 42 08 16',
      earnings: 53200,
    ),
    AdminDriver(
      name: 'Sena Koudjo',
      initials: 'SK',
      status: 'En ligne',
      deliveries: 11,
      rating: 4.7,
      vehicle: 'Moto · 4105 EF',
      phone: '+228 98 03 17 44',
      earnings: 41800,
    ),
    AdminDriver(
      name: 'Eyram Agbeko',
      initials: 'EA',
      status: 'Hors ligne',
      deliveries: 9,
      rating: 4.6,
      vehicle: 'Moto · 5321 GH',
      phone: '+228 97 44 10 29',
      earnings: 34200,
    ),
    AdminDriver(
      name: 'Afi Mensah',
      initials: 'AM',
      status: 'En attente',
      deliveries: 0,
      rating: 0,
      vehicle: 'Moto · à vérifier',
      phone: '+228 99 12 06 71',
      documentsVerified: false,
    ),
  ];

  final transactions = <AdminTransaction>[
    AdminTransaction(
      reference: '#MD-2048',
      type: 'Encaissement',
      label: 'Commande Afi Kossi',
      detail: 'Mobile money · paiement confirmé',
      amount: 8600,
      time: 'Il y a 4 min',
      status: FinanceOperationStatus.confirmed,
    ),
    AdminTransaction(
      reference: '#MD-2047',
      type: 'Encaissement',
      label: 'Commande Koffi Mensah',
      detail: 'Mobile money · paiement confirmé',
      amount: 7200,
      time: 'Il y a 9 min',
      status: FinanceOperationStatus.confirmed,
    ),
    AdminTransaction(
      reference: '#MD-2046',
      type: 'Encaissement',
      label: 'Commande Ama Lawson',
      detail: 'Carte · paiement confirmé',
      amount: 5500,
      time: 'Il y a 13 min',
      status: FinanceOperationStatus.confirmed,
    ),
    AdminTransaction(
      reference: '#MD-2045',
      type: 'Encaissement',
      label: 'Commande Kodjo Dodzi',
      detail: 'Mobile money · paiement confirmé',
      amount: 10500,
      time: 'Il y a 20 min',
      status: FinanceOperationStatus.confirmed,
    ),
    AdminTransaction(
      reference: '#MD-2044',
      type: 'Encaissement',
      label: 'Commande Mawusi Afi',
      detail: 'Mobile money · paiement confirmé',
      amount: 4800,
      time: 'Il y a 31 min',
      status: FinanceOperationStatus.confirmed,
    ),
    AdminTransaction(
      reference: '#MD-2039',
      type: 'Remboursement',
      label: 'Article manquant · Sena K.',
      detail: 'À valider par les finances',
      amount: 12500,
      time: 'Il y a 28 min',
      status: FinanceOperationStatus.pending,
    ),
    AdminTransaction(
      reference: 'VERSEMENT-071',
      type: 'Versement livreur',
      label: 'Kossi Amouzou',
      detail: '18 courses clôturées',
      amount: 68400,
      time: 'Aujourd’hui · 08:00',
      status: FinanceOperationStatus.pending,
    ),
    AdminTransaction(
      reference: 'ACHAT-118',
      type: 'Achat stock',
      label: 'Fournisseur Volaille Togo',
      detail: 'Réception poulet entier · bon #BT-118',
      amount: 146000,
      time: 'Aujourd’hui · 07:40',
      status: FinanceOperationStatus.paid,
    ),
  ];

  final customers = <AdminCustomer>[
    AdminCustomer(
      name: 'Afi Kossi',
      email: 'afi.kossi@email.com',
      city: 'Lomé · Bè-Klikamé',
      orders: 24,
      totalSpent: 186400,
      segment: 'Très fidèle',
      lastActivity: 'Commande il y a 4 min',
    ),
    AdminCustomer(
      name: 'Koffi Mensah',
      email: 'koffi.mensah@email.com',
      city: 'Lomé · Tokoin',
      orders: 17,
      totalSpent: 132800,
      segment: 'Actif',
      lastActivity: 'Commande il y a 9 min',
    ),
    AdminCustomer(
      name: 'Ama Lawson',
      email: 'ama.lawson@email.com',
      city: 'Lomé · Agoè',
      orders: 9,
      totalSpent: 58400,
      segment: 'À relancer',
      lastActivity: 'Dernière commande il y a 21 jours',
      followUp: true,
    ),
    AdminCustomer(
      name: 'Kodjo Dodzi',
      email: 'kodjo.dodzi@email.com',
      city: 'Lomé · Adidogomé',
      orders: 31,
      totalSpent: 248500,
      segment: 'VIP',
      lastActivity: 'Commande il y a 20 min',
    ),
  ];

  final campaigns = <AdminCampaign>[
    AdminCampaign(
      name: 'Miam du week-end',
      channel: 'Push',
      audience: 'Clients actifs',
      status: 'Active',
      reach: 2840,
      openRate: .184,
      conversions: 126,
    ),
    AdminCampaign(
      name: 'Bienvenue chez MIADOUNOU',
      channel: 'Automatisation',
      audience: 'Nouveaux clients',
      status: 'Active',
      reach: 540,
      openRate: .241,
      conversions: 82,
    ),
    AdminCampaign(
      name: 'Fidélité octobre',
      channel: 'Promotion',
      audience: 'Clients fidèles',
      status: 'Brouillon',
      reach: 1240,
      openRate: 0,
      conversions: 0,
    ),
  ];

  final staffMembers = <AdminStaffMember>[
    AdminStaffMember(
      name: 'Jean Dossou',
      initials: 'JD',
      role: 'Administrateur',
      scope: 'Toutes les cuisines',
      status: 'Actif',
    ),
    AdminStaffMember(
      name: 'Mawuli Mensah',
      initials: 'MM',
      role: 'Manager de cuisine',
      scope: 'Lomé Centre',
      status: 'Actif',
    ),
    AdminStaffMember(
      name: 'Sena Koudjo',
      initials: 'SK',
      role: 'Opérateur',
      scope: 'Agoè',
      status: 'Actif',
    ),
    AdminStaffMember(
      name: 'Afi Kossi',
      initials: 'AK',
      role: 'Support client',
      scope: 'National',
      status: 'En attente',
    ),
  ];

  final auditLogs = <AdminAuditEvent>[
    const AdminAuditEvent(
      action: 'Documents livreur validés',
      actor: 'Jean Dossou',
      scope: 'Livreurs',
      detail: 'Contrôle du dossier de Kossi Amouzou',
      time: 'Il y a 18 min',
      severity: AuditSeverity.info,
    ),
    const AdminAuditEvent(
      action: 'Remboursement à traiter',
      actor: 'Système',
      scope: 'Finances',
      detail: '#MD-2039 · article manquant · 12 500 F',
      time: 'Il y a 28 min',
      severity: AuditSeverity.warning,
    ),
    const AdminAuditEvent(
      action: 'Accès administrateur',
      actor: 'Jean Dossou',
      scope: 'Sécurité',
      detail: 'Connexion réussie depuis le poste de contrôle',
      time: 'Aujourd’hui · 08:42',
      severity: AuditSeverity.info,
    ),
  ];

  bool notificationsEnabled = true;
  bool autoRefreshEnabled = true;
  bool reducedMotionEnabled = false;
  bool networkErrorSimulation = false;

  String get currentRole => 'Administrateur';
  String get currentScope => 'Toutes les cuisines';

  int get pendingOrders => orders
      .where(
        (o) =>
            o.status == OrderStatus.newOrder ||
            o.status == OrderStatus.preparing,
      )
      .length;
  int get lowStock => ingredients.where((i) => i.quantity < i.minimum).length;

  int get activeCustomers =>
      customers.where((customer) => customer.segment != 'À relancer').length;

  int get pendingFollowUps =>
      customers.where((customer) => customer.followUp).length;

  int get activeCampaigns =>
      campaigns.where((campaign) => campaign.status == 'Active').length;

  int get pendingStaffInvites =>
      staffMembers.where((member) => member.status == 'En attente').length;

  int get pendingDriverDocuments =>
      drivers.where((driver) => !driver.documentsVerified).length;

  int get amountToPay => transactions
      .where(
        (transaction) =>
            transaction.type == 'Versement livreur' &&
            transaction.status == FinanceOperationStatus.pending,
      )
      .fold(0, (total, transaction) => total + transaction.amount);

  void updateOrder(AdminOrder order, OrderStatus status) {
    if (order.status == status) return;
    order.status = status;
    _record(order, 'Statut de commande modifié', status.label);
    notifyListeners();
  }

  void advanceProduction(AdminOrder order) {
    final next = switch (order.productionStage) {
      ProductionStage.newOrder => ProductionStage.queued,
      ProductionStage.queued => ProductionStage.preparing,
      ProductionStage.preparing => ProductionStage.ready,
      ProductionStage.ready => ProductionStage.ready,
      ProductionStage.issue => ProductionStage.queued,
    };
    updateProduction(order, next);
  }

  void updateProduction(AdminOrder order, ProductionStage stage) {
    if (order.productionStage == stage) return;
    order.productionStage = stage;
    _record(order, stage.label, 'Mise à jour du poste de cuisine');
    if (stage == ProductionStage.ready &&
        (order.status == OrderStatus.newOrder ||
            order.status == OrderStatus.preparing)) {
      order.status = OrderStatus.ready;
    }
    notifyListeners();
  }

  void reportProductionIssue(AdminOrder order) {
    if (order.productionStage == ProductionStage.issue) return;
    order.productionStage = ProductionStage.issue;
    _record(order, 'Problème signalé', 'Contrôle requis par la cuisine');
    notifyListeners();
  }

  void assignDriver(AdminOrder order, AdminDriver driver) {
    if (order.driver == driver.name) return;
    final previousDriver = order.driver;
    order.driver = driver.name;
    if (order.status == OrderStatus.ready) {
      order.status = OrderStatus.delivering;
    }
    if (previousDriver == null) {
      driver.deliveries += 1;
      driver.earnings += 1800;
    }
    _record(order, 'Course affectée', '${driver.name} · ${order.zone}');
    _audit('Course affectée', 'Dispatch', '${order.id} → ${driver.name}');
    notifyListeners();
  }

  void toggleDriverAvailability(AdminDriver driver) {
    if (!driver.documentsVerified || driver.status == 'En course') return;
    driver.status = driver.status == 'En ligne' ? 'Hors ligne' : 'En ligne';
    notifyListeners();
  }

  void validateDriverDocuments(AdminDriver driver) {
    if (driver.documentsVerified) return;
    driver.documentsVerified = true;
    driver.status = 'Hors ligne';
    _audit('Documents livreur validés', 'Livreurs', driver.name);
    notifyListeners();
  }

  void settleTransaction(AdminTransaction transaction) {
    if (transaction.status == FinanceOperationStatus.pending) {
      transaction.status = transaction.type == 'Remboursement'
          ? FinanceOperationStatus.refunded
          : FinanceOperationStatus.paid;
      _audit(
        transaction.type == 'Remboursement'
            ? 'Remboursement validé'
            : 'Versement livreur effectué',
        'Finances',
        '${transaction.reference} · ${formatXof(transaction.amount)}',
        severity: transaction.type == 'Remboursement'
            ? AuditSeverity.warning
            : AuditSeverity.info,
      );
      notifyListeners();
    }
  }

  void toggleCustomerFollowUp(AdminCustomer customer) {
    customer.followUp = !customer.followUp;
    notifyListeners();
  }

  void toggleCampaign(AdminCampaign campaign) {
    if (campaign.status == 'Brouillon') {
      campaign.status = 'Active';
    } else {
      campaign.status = campaign.status == 'Active' ? 'En pause' : 'Active';
    }
    _audit(
      'Campagne modifiée',
      'Marketing',
      '${campaign.name} · ${campaign.status}',
    );
    notifyListeners();
  }

  void addCampaign(AdminCampaign campaign) {
    campaigns.insert(0, campaign);
    notifyListeners();
  }

  void inviteStaff(AdminStaffMember member) {
    staffMembers.add(member);
    notifyListeners();
  }

  void toggleStaffStatus(AdminStaffMember member) {
    member.status = member.status == 'Actif' ? 'Suspendu' : 'Actif';
    notifyListeners();
  }

  void approveStaffInvite(AdminStaffMember member) {
    if (member.status != 'En attente') return;
    member.status = 'Actif';
    _audit('Invitation approuvée', 'Personnel', member.name);
    notifyListeners();
  }

  bool get isOnline => !networkErrorSimulation;

  void toggleNotifications(bool value) {
    notificationsEnabled = value;
    _audit(
      'Notifications modifiées',
      'Paramètres',
      value ? 'Activées' : 'Désactivées',
    );
    notifyListeners();
  }

  void toggleAutoRefresh(bool value) {
    autoRefreshEnabled = value;
    _audit(
      'Actualisation modifiée',
      'Paramètres',
      value ? 'Activée' : 'Désactivée',
    );
    notifyListeners();
  }

  void toggleReducedMotion(bool value) {
    reducedMotionEnabled = value;
    _audit(
      'Accessibilité modifiée',
      'Paramètres',
      value ? 'Animations réduites' : 'Animations standard',
    );
    notifyListeners();
  }

  void simulateNetworkError() {
    networkErrorSimulation = !networkErrorSimulation;
    notifyListeners();
  }

  void resetSettings() {
    notificationsEnabled = true;
    autoRefreshEnabled = true;
    reducedMotionEnabled = false;
    networkErrorSimulation = false;
    _audit(
      'Préférences réinitialisées',
      'Paramètres',
      'Valeurs par défaut restaurées',
    );
    notifyListeners();
  }

  void clearAuditLogs() {
    auditLogs.clear();
    notifyListeners();
  }

  void _audit(
    String action,
    String scope,
    String detail, {
    AuditSeverity severity = AuditSeverity.info,
  }) {
    auditLogs.insert(
      0,
      AdminAuditEvent(
        action: action,
        actor: 'Jean Dossou',
        scope: scope,
        detail: detail,
        time: 'À l’instant',
        severity: severity,
      ),
    );
  }

  void _record(AdminOrder order, String label, String detail) {
    order.history.insert(
      0,
      AdminOrderEvent(label: label, detail: detail, time: 'À l’instant'),
    );
  }

  void toggleProduct(AdminProduct product) {
    product.available = !product.available;
    notifyListeners();
  }

  void toggleKitchen(AdminKitchen kitchen) {
    kitchen.open = !kitchen.open;
    notifyListeners();
  }

  void simulateStockout(AdminIngredient ingredient) {
    ingredient.quantity = ingredient.quantity < ingredient.minimum
        ? ingredient.minimum + 8
        : 0;
    notifyListeners();
  }

  void simulateRecipePreparation(AdminRecipe recipe) {
    for (final line in recipe.lines) {
      final ingredient = ingredients.firstWhere(
        (item) => item.name == line.ingredient,
      );
      ingredient.quantity = (ingredient.quantity - line.quantity).clamp(
        0,
        double.infinity,
      );
      stockMovements.insert(
        0,
        AdminStockMovement(
          ingredient: line.ingredient,
          type: 'Sortie',
          quantity: line.quantity,
          unit: line.unit,
          reason: 'Préparation ${recipe.product}',
          time: 'À l’instant',
        ),
      );
    }
    notifyListeners();
  }

  void toggleOptionGroup(AdminOptionGroup group) {
    group.available = !group.available;
    notifyListeners();
  }

  void toggleOption(AdminOptionChoice option) {
    option.available = !option.available;
    notifyListeners();
  }

  void addOptionGroup(AdminOptionGroup group) {
    optionGroups.add(group);
    notifyListeners();
  }

  void addOption(AdminOptionGroup group, AdminOptionChoice option) {
    group.options.add(option);
    notifyListeners();
  }

  void addProduct(AdminProduct product) {
    products.insert(0, product);
    notifyListeners();
  }

  void updateProduct(
    AdminProduct product, {
    required String name,
    required double price,
    required String description,
  }) {
    product.name = name;
    product.price = price;
    product.description = description;
    notifyListeners();
  }
}

class NavEntry {
  const NavEntry(this.label, this.icon, this.page);
  final String label;
  final IconData icon;
  final int page;
}

class AdminShell extends StatefulWidget {
  const AdminShell({
    required this.store,
    this.dashboard,
    this.user,
    this.api,
    this.demoMode = false,
    this.onSignOut,
    super.key,
  });
  final AdminStore store;
  final AdminDashboardSnapshot? dashboard;
  final AdminUser? user;
  final AdminApiClient? api;
  final bool demoMode;
  final Future<void> Function()? onSignOut;

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> with WidgetsBindingObserver {
  AdminLiveSync? _live;
  DateTime? _lastLiveRead;
  String? _orderSearch;
  int selectedPage = 0;
  bool sidebarExpanded = true;
  String selectedKitchen = 'Lomé Centre';
  final searchController = TextEditingController();
  AdminDashboardSnapshot? _dashboard;
  bool _dashboardLoading = false;
  String? _dashboardError;
  int _dashboardRequestId = 0;
  AdminKitchenScope? get _scope => widget.api?.kitchenScope;

  AdminNavigation? _navigation;
  String? _routeError;
  bool _applyingRoute = false;
  int _routeGeneration = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final navigation = AdminNavigationScope.read(context);
    if (_navigation != navigation) {
      _navigation?.removeListener(_routeChanged);
      _navigation = navigation;
      navigation?.addListener(_routeChanged);
      _routeChanged();
    }
  }

  void _routeChanged() {
    final generation = ++_routeGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || generation != _routeGeneration || _navigation == null) {
        return;
      }
      final location = _navigation!.location;
      if (location.landing && !_pageAllowed(location.page)) {
        _navigation!.go(
          AdminLocation(page: selectedPage, kitchen: _scope?.selectedId),
        );
        return;
      }
      Navigator.of(context).popUntil((route) => route.isFirst);
      String? error;
      if (!location.valid) {
        error = 'Lien invalide ou module inconnu.';
      } else if (!_pageAllowed(location.page)) {
        error = 'Ton profil métier ne permet pas de consulter ce module.';
      } else if (location.kitchen != null && _scope != null) {
        final requested = location.kitchen == 'all' ? null : location.kitchen;
        if (!_scope!.hasAccess ||
            (requested == null && !_scope!.globalAllowed) ||
            (requested != null &&
                !_scope!.kitchens.any((k) => k.id == requested))) {
          error = 'La cuisine de ce lien ne fait pas partie de ton périmètre.';
        } else {
          _applyingRoute = true;
          try {
            _scope!.select(requested);
          } finally {
            _applyingRoute = false;
          }
        }
      }
      setState(() {
        _routeError = error;
        if (error == null) selectedPage = location.page;
        _orderSearch = null;
      });
      if (error != null ||
          location.id == null ||
          widget.demoMode ||
          widget.api == null) {
        return;
      }
      await showDialog<void>(
        context: context,
        builder: (_) => LinkedRecord(
          api: widget.api!,
          page: location.page,
          id: location.id!,
          isAdmin: widget.user?.role == 'ADMIN',
        ),
      );
      if (!mounted || generation != _routeGeneration) return;
      // Closing a dossier replaces its URL; browser Back still returns to the prior module.
      Router.neglect(
        context,
        () => _navigation!.go(
          AdminLocation(page: location.page, kitchen: location.kitchen),
        ),
      );
    });
  }

  String _pagePermission(int page) =>
      const {
        0: 'dashboard.read',
        1: 'orders.read',
        2: 'production.read',
        3: 'catalog.read',
        4: 'catalog.read',
        5: 'inventory.read',
        7: 'dispatch.read',
        8: 'drivers.read',
        9: 'finance.read',
        10: 'customers.read',
        11: 'marketing.read',
        12: 'iam.manage',
        13: 'reports.read',
        14: 'audit.read',
        17: 'support.read',
        18: 'cake.read',
        19: 'system.read',
        20: 'inventory.read',
        21: 'orders.read',
      }[page] ??
      '';

  bool _pageAllowed(int page) =>
      widget.demoMode ||
      widget.api?.permissions == null ||
      widget.api!.allows(_pagePermission(page));

  @override
  void initState() {
    super.initState();
    _dashboard = widget.dashboard;
    if (!_pageAllowed(selectedPage)) {
      selectedPage = [for (var page = 0; page <= 21; page++) page]
          .firstWhere(_pageAllowed, orElse: () => 16);
    }
    if (widget.dashboard?.period != null) {
      widget.api?.dashboardPeriod.accept(widget.dashboard!.period!);
    }
    final scope = _scope;
    var configuredHere = false;
    if (scope != null &&
        !scope.configured &&
        widget.user != null &&
        widget.dashboard != null) {
      scope.configure(
        widget.dashboard!.kitchens,
        role: widget.user!.role,
        staffKitchenId: widget.user!.kitchenId,
      );
      configuredHere = true;
    }
    if (widget.api != null && !widget.demoMode) {
      _live = AdminLiveSync(widget.api!)..addListener(_onLiveUpdated);
      WidgetsBinding.instance.addObserver(this);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _live?.refresh();
      });
    }
    scope?.addListener(_onKitchenChanged);
    widget.api?.recoveryVersion.addListener(_onMutationRecovered);
    if (widget.api != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.api!.mutations.load();
      });
    }
    if (scope != null &&
        scope.hasAccess &&
        (configuredHere || _dashboard == null)) {
      _dashboard = null;
      if (_live == null) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _refreshDashboard(),
        );
      }
    }
  }

  void _onLiveUpdated() {
    if (!mounted) return;
    final sync = _live!;
    if (sync.syncedAt != null && sync.syncedAt != _lastLiveRead) {
      _lastLiveRead = sync.syncedAt;
      if (sync.dashboard?.period != null) {
        widget.api!.dashboardPeriod.accept(sync.dashboard!.period!);
      }
      setState(() {
        if (sync.dashboard != null) {
          _dashboard = sync.dashboard;
          _dashboardError = null;
        }
      });
      widget.api!.liveVersion.value++;
    } else {
      setState(() {});
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _live?.setForeground(state == AppLifecycleState.resumed);
  }

  Future<void> _openLiveOrder(String id) async {
    try {
      final rows = await widget.api!.fetchOrders(search: id, page: 1, limit: 1);
      if (!mounted) return;
      if (!rows.items.any((item) => item.id == id)) {
        _snack(
          context,
          'Commande absente du périmètre choisi. Choisis sa cuisine.',
        );
        return;
      }
      if (AdminNavigationScope.open(
        context,
        1,
        id: id,
        kitchen: _scope == null ? null : (_scope!.selectedId ?? 'all'),
      )) {
        return;
      }
      Navigator.of(context).popUntil((route) => route.isFirst);
      setState(() {
        selectedPage = 1;
        _orderSearch = id;
      });
    } catch (_) {
      if (mounted) _snack(context, 'Commande indisponible dans ce périmètre.');
    }
  }

  void _onMutationRecovered() {
    if (mounted) _refreshDashboard();
  }

  void _onKitchenChanged() {
    if (!mounted) return;
    if (!_applyingRoute && _navigation != null) {
      AdminNavigationScope.open(
        context,
        selectedPage,
        kitchen: _scope?.selectedId ?? 'all',
      );
    }
    // Close overlays belonging to the old context before recreating its pages.
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() {
      _dashboard = null;
      _dashboardError = null;
    });
    _refreshDashboard();
    widget.api?.mutations.load(page: 1);
  }

  Future<void> _refreshDashboard() async {
    if (!mounted || widget.api == null || _scope?.hasAccess != true) return;
    if (widget.api!.permissions != null &&
        !widget.api!.allows('dashboard.read')) {
      return;
    }
    final revision = _scope!.revision;
    final requestId = ++_dashboardRequestId;
    setState(() {
      _dashboardLoading = true;
      _dashboardError = null;
    });
    try {
      final dashboard = await widget.api!.fetchDashboard(
        range: widget.api!.dashboardPeriod.preset,
      );
      if (!mounted ||
          revision != _scope!.revision ||
          requestId != _dashboardRequestId) {
        return;
      }
      if (dashboard.period != null) {
        widget.api!.dashboardPeriod.accept(dashboard.period!);
      }
      setState(() => _dashboard = dashboard);
    } catch (error) {
      if (!mounted ||
          revision != _scope!.revision ||
          requestId != _dashboardRequestId) {
        return;
      }
      setState(
        () =>
            _dashboardError = 'Impossible de charger cette cuisine. Réessaie.',
      );
    } finally {
      if (mounted &&
          revision == _scope!.revision &&
          requestId == _dashboardRequestId) {
        setState(() => _dashboardLoading = false);
      }
    }
  }

  final nav = const [
    NavEntry('Tableau de bord', Icons.dashboard_outlined, 0),
    NavEntry('Commandes', Icons.shopping_bag_outlined, 1),
    NavEntry('Poste de cuisine', Icons.soup_kitchen_outlined, 2),
    NavEntry('Catalogue', Icons.restaurant_menu_outlined, 3),
    NavEntry('Food Builder', Icons.tune_outlined, 4),
    NavEntry('Stocks & recettes', Icons.inventory_2_outlined, 5),
    NavEntry('Inventaire', Icons.fact_check_outlined, 20),
    NavEntry('Cuisines & réseau', Icons.storefront_outlined, 6),
    NavEntry('Dispatch', Icons.route_outlined, 7),
    NavEntry('Livreurs', Icons.delivery_dining_outlined, 8),
    NavEntry('Finances', Icons.account_balance_wallet_outlined, 9),
    NavEntry('Clients', Icons.people_outline, 10),
    NavEntry('Marketing', Icons.campaign_outlined, 11),
    NavEntry('Personnel', Icons.badge_outlined, 12),
    NavEntry('Rapports', Icons.bar_chart_outlined, 13),
    NavEntry('Audit & sécurité', Icons.policy_outlined, 14),
    NavEntry('Assistant IA', Icons.auto_awesome_outlined, 15),
    NavEntry('Paramètres', Icons.settings_outlined, 16),
    NavEntry('Assistance', Icons.support_agent_outlined, 17),
    NavEntry('Devis Cake', Icons.cake_outlined, 18),
    NavEntry('Supervision API', Icons.monitor_heart_outlined, 19),
    NavEntry('Supervision EXPRESS', Icons.local_shipping_outlined, 21),
  ];

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _live?.removeListener(_onLiveUpdated);
    _live?.dispose();
    _scope?.removeListener(_onKitchenChanged);
    widget.api?.recoveryVersion.removeListener(_onMutationRecovered);
    _routeGeneration++;
    _navigation?.removeListener(_routeChanged);
    searchController.dispose();
    super.dispose();
  }

  void goTo(int page) {
    if (!_pageAllowed(page)) return;
    if (AdminNavigationScope.open(
      context,
      page,
      kitchen: _scope == null ? null : (_scope!.selectedId ?? 'all'),
    )) {
      return;
    }
    setState(() {
      selectedPage = page;
      _orderSearch = null;
      _routeError = null;
    });
    if (page == 0 && widget.api != null) _refreshDashboard();
    if (Navigator.of(context).canPop() &&
        MediaQuery.sizeOf(context).width < 980) {
      Navigator.pop(context);
    }
  }

  String? get _defaultKitchenId {
    if (widget.api != null) return _scope?.selectedId;
    final kitchens =
        widget.dashboard?.kitchens ?? const <AdminDashboardKitchen>[];
    return kitchens.isEmpty ? null : kitchens.first.id;
  }

  @override
  Widget build(BuildContext context) {
    final isCompact = MediaQuery.sizeOf(context).width < 980;
    return AnimatedBuilder(
      animation: widget.store,
      builder: (context, _) => Scaffold(
        drawer: isCompact ? Drawer(child: _buildSidebar(compact: true)) : null,
        body: Row(
          children: [
            if (!isCompact) _buildSidebar(),
            Expanded(
              child: Column(
                children: [
                  Builder(
                    builder: (scaffoldContext) =>
                        _buildTopbar(isCompact, scaffoldContext),
                  ),
                  if (_live != null) LiveSyncBar(sync: _live!),
                  if (widget.api != null)
                    MutationRecoveryBanner(api: widget.api!),
                  Expanded(
                    child: KeyedSubtree(
                      key: ValueKey(
                        '$selectedPage:${_scope?.revision ?? 0}:${_orderSearch ?? ''}:${_navigation?.location.id ?? ''}',
                      ),
                      child: _routeError != null
                          ? PermissionState(
                              title: 'Lien indisponible',
                              detail: _routeError!,
                            )
                          : FocusTraversalGroup(
                              child: _scopedPage(selectedPage),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSidebar({bool compact = false}) {
    final width = compact ? 280.0 : (sidebarExpanded ? 258.0 : 82.0);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: width,
      color: Colors.white,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 16, 28),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF45D3B),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: const Icon(Icons.auto_awesome, color: Colors.white),
                  ),
                  if (compact || sidebarExpanded) ...[
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text(
                        'MIADOUNOU\nADMIN',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          height: 1.05,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                  ],
                  if (!compact)
                    IconButton(
                      tooltip: sidebarExpanded
                          ? 'Réduire la navigation'
                          : 'Développer la navigation',
                      onPressed: () =>
                          setState(() => sidebarExpanded = !sidebarExpanded),
                      icon: Icon(
                        sidebarExpanded
                            ? Icons.chevron_left
                            : Icons.chevron_right,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (final item in nav)
                    _navItem(item, compact || sidebarExpanded),
                ],
              ),
            ),
            if (compact || sidebarExpanded)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Card(
                  color: const Color(0xFFFFF2EE),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 18,
                          backgroundColor: Color(0xFFF45D3B),
                          child: Text(
                            _initials(
                              widget.user?.displayName ??
                                  (widget.demoMode ? 'Jean Dossou' : 'Admin'),
                            ),
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.user?.displayName ??
                                    (widget.demoMode
                                        ? 'Jean Dossou'
                                        : 'Compte Admin'),
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                              Text(
                                widget.user?.role ?? 'Administrateur',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF667085),
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Paramètres du compte',
                          onPressed: () => goTo(16),
                          icon: const Icon(Icons.more_horiz, size: 20),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _navItem(NavEntry item, bool showLabel) {
    final selected = selectedPage == item.page;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Semantics(
        button: true,
        selected: selected,
        label: showLabel ? null : item.label,
        child: Tooltip(
          message: showLabel ? '' : item.label,
          excludeFromSemantics: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => goTo(item.page),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: EdgeInsets.symmetric(
                horizontal: showLabel ? 12 : 17,
                vertical: 12,
              ),
              decoration: BoxDecoration(
                color: selected ? const Color(0xFFFFE9E3) : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(
                    item.icon,
                    size: 21,
                    color: selected
                        ? const Color(0xFFAD351E)
                        : const Color(0xFF667085),
                  ),
                  if (showLabel) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        item.label,
                        style: TextStyle(
                          fontWeight: selected
                              ? FontWeight.w800
                              : FontWeight.w600,
                          color: selected
                              ? const Color(0xFFAD351E)
                              : const Color(0xFF475467),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopbar(bool compact, BuildContext scaffoldContext) {
    // Sur téléphone, le menu, la cuisine et la déconnexion doivent rester visibles.
    final phone = MediaQuery.sizeOf(context).width < 480;
    return Container(
      height: 76,
      padding: EdgeInsets.symmetric(horizontal: compact ? 16 : 30),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFEFF1F4))),
      ),
      child: Row(
        children: [
          if (!phone) const CopyAdminLink(),
          if (compact)
            IconButton(
              onPressed: () => Scaffold.of(scaffoldContext).openDrawer(),
              tooltip: 'Ouvrir la navigation',
              icon: const Icon(Icons.menu_rounded),
            ),
          if (phone)
            IconButton(
              tooltip: 'Rechercher une commande',
              onPressed: _askSearch,
              icon: const Icon(Icons.search),
            )
          else
            Expanded(
              child: SizedBox(
                height: 42,
                child: TextField(
                  controller: searchController,
                  onSubmitted: (value) {
                    if (value.trim().isNotEmpty) _showSearch(value.trim());
                  },
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search, size: 20),
                    hintText: 'Rechercher une commande dans le périmètre…',
                    contentPadding: EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
            ),
          if (widget.api != null && phone)
            Expanded(
              child: KitchenSelector(
                scope: widget.api!.kitchenScope,
                compact: compact,
              ),
            )
          else if (phone)
            const Spacer()
          else if (widget.api != null) ...[
            const SizedBox(width: 12),
            KitchenSelector(scope: widget.api!.kitchenScope, compact: compact),
          ],
          if (!compact) ...[
            const SizedBox(width: 14),
            if (widget.api == null)
              Container(
                height: 42,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF7F8FA),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: selectedKitchen,
                    icon: const Icon(Icons.expand_more, size: 18),
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: const Color(0xFF344054),
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'Lomé Centre',
                        child: Text('Lomé Centre'),
                      ),
                      DropdownMenuItem(value: 'Agoè', child: Text('Agoè')),
                      DropdownMenuItem(
                        value: 'Cotonou',
                        child: Text('Cotonou'),
                      ),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => selectedKitchen = value);
                      }
                    },
                  ),
                ),
              ),
            const SizedBox(width: 10),
            Container(
              height: 30,
              padding: const EdgeInsets.symmetric(horizontal: 9),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF2EE),
                borderRadius: BorderRadius.circular(20),
              ),
              alignment: Alignment.center,
              child: Text(
                widget.demoMode
                    ? 'DÉMO LOCALE'
                    : (selectedPage != 15 ? 'API CORE' : 'NON RACCORDÉ'),
                style: TextStyle(
                  color: Color(0xFFF45D3B),
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                  letterSpacing: .5,
                ),
              ),
            ),
          ],
          if (!phone) const SizedBox(width: 14),
          IconButton(
            onPressed: () => _showNotifications(),
            icon: Badge(
              isLabelVisible: widget.demoMode || (_live?.unread ?? 0) > 0,
              label: _live == null ? null : Text('${_live!.unread}'),
              child: const Icon(Icons.notifications_none_rounded),
            ),
          ),
          if (!widget.demoMode && widget.onSignOut != null)
            IconButton(
              tooltip: 'Se déconnecter',
              onPressed: () => widget.onSignOut!(),
              icon: const Icon(Icons.logout_outlined),
            ),
          if (!phone) ...[
            const SizedBox(width: 8),
            CircleAvatar(
              radius: 18,
              backgroundColor: Color(0xFFFFDAD0),
              child: Text(
                _initials(
                  widget.user?.displayName ??
                      (widget.demoMode ? 'Jean Dossou' : 'Admin'),
                ),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF9A321E),
                ),
              ),
            ),
          ],
          if (!compact) ...[
            const SizedBox(width: 9),
            Text(
              widget.user?.displayName ??
                  (widget.demoMode ? 'Jean Dossou' : 'Compte Admin'),
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ],
      ),
    );
  }

  Widget _pageFor(int page) => switch (page) {
    0 => DashboardPage(
      store: widget.store,
      goTo: goTo,
      dashboard: _dashboard,
      demoMode: widget.demoMode,
      onRefresh: widget.api == null ? null : _refreshDashboard,
      refreshing: _dashboardLoading,
      error: _dashboardError,
      periodPreset: widget.api?.dashboardPeriod.preset ?? 'today',
      onPeriodChanged: widget.api == null
          ? null
          : (value) {
              widget.api!.dashboardPeriod.choosePreset(value);
              _refreshDashboard();
            },
    ),
    1 => OrdersPage(
      store: widget.store,
      api: widget.api,
      role: widget.user?.role,
      initialSearch: _orderSearch,
      demoMode: widget.demoMode,
    ),
    2 => KitchenPage(
      store: widget.store,
      api: widget.api,
      demoMode: widget.demoMode,
    ),
    3 => CatalogPage(
      store: widget.store,
      api: widget.api,
      kitchenId: _defaultKitchenId,
    ),
    4 => FoodBuilderPage(store: widget.store),
    5 => InventoryPage(
      store: widget.store,
      api: widget.api,
      kitchenId: _defaultKitchenId,
    ),
    6 => NetworkPage(store: widget.store),
    7 => DispatchPage(store: widget.store),
    8 => DriversPage(store: widget.store),
    9 => FinancePage(
      store: widget.store,
      api: widget.api,
      role: widget.user?.role,
      kitchenId: _defaultKitchenId,
    ),
    10 => ClientsPage(store: widget.store),
    11 => MarketingPage(store: widget.store),
    12 => PersonnelPage(store: widget.store),
    13 => ReportsPage(store: widget.store),
    14 => AuditPage(store: widget.store),
    18 => const PageFrame(
      title: 'Devis Cake',
      subtitle: 'Connexion requise',
      child: Text(
        'Connecte-toi au Core API pour consulter les demandes de devis Cake.',
      ),
    ),
    15 => const AiPage(),
    19 || 20 => const PageFrame(
      title: 'Module non raccordé',
      subtitle: 'Connexion requise',
      child: Text(
        'Ce module lit uniquement les données du Core API : il n’a pas de version de démonstration.',
      ),
    ),
    _ => SettingsPage(store: widget.store),
  };

  Widget _scopedPage(int page) {
    if (!_pageAllowed(page)) {
      return const PermissionState(
        title: 'Permission insuffisante',
        detail: 'Ton profil métier ne permet pas de consulter ce module.',
      );
    }
    if (!widget.demoMode && page == 18 && widget.api != null) {
      return CakeQuotesPanel(api: widget.api!);
    }
    if (!widget.demoMode && page == 13 && widget.api != null) {
      return ReportsPanel(api: widget.api!);
    }
    if (!widget.demoMode &&
        widget.api != null &&
        (operationResources.containsKey(page) || page == 13)) {
      return OperationsPage(
        api: widget.api!,
        page: page,
        role: widget.user?.role ?? '',
      );
    }
    if (!widget.demoMode && page == 4 && widget.api != null) {
      return CatalogConfigurationPage(api: widget.api!);
    }
    if (!widget.demoMode && page == 20 && widget.api != null) {
      return StockTakePage(
        key: ValueKey('inventory-$_defaultKitchenId'),
        api: widget.api!,
        kitchenId: _defaultKitchenId,
      );
    }
    if (!widget.demoMode && page == 19 && widget.api != null) {
      return SystemPage(api: widget.api!);
    }
    if (page == 21) {
      return widget.demoMode || widget.api == null
          ? const PermissionState(
              title: 'Supervision EXPRESS',
              detail: 'Disponible uniquement avec le Core API : aucune donnée de démonstration n’est affichée.',
            )
          : ExpressSupervisionPage(
              key: ValueKey('express-$_defaultKitchenId'),
              api: widget.api!,
              kitchenId: _defaultKitchenId,
            );
    }
    if (!widget.demoMode && page == 16 && _live != null) {
      if (widget.api?.allows('settings.read') != true) {
        return LivePreferences(sync: _live!);
      }
      return DefaultTabController(
        length: 2,
        child: Column(
          children: [
            const TabBar(
              isScrollable: true,
              tabs: [
                Tab(text: 'Établissement'),
                Tab(text: 'Ma session'),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  BusinessSettingsPanel(
                    api: widget.api!,
                    onOpenKitchens: () => goTo(6),
                  ),
                  LivePreferences(sync: _live!),
                ],
              ),
            ),
          ],
        ),
      );
    }
    if (!widget.demoMode &&
        (widget.api == null || ![0, 1, 2, 3, 5, 9].contains(page))) {
      return PageFrame(
        title: 'Module non raccordé',
        subtitle: 'Module non raccordé au Core API',
        child: const Card(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              children: [
                Text(
                  'Non raccordé : aucune donnée de démonstration ni action simulée en session réelle.',
                ),
                SizedBox(height: 16),
                FilledButton(
                  onPressed: null,
                  child: Text('Action indisponible'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (widget.api != null && [0, 1, 2, 3, 5, 9].contains(page)) {
      if (_scope?.hasAccess != true) {
        return const PermissionState(
          title: 'Aucune cuisine autorisée',
          detail: 'Demande une affectation à une cuisine à un administrateur.',
        );
      }
      if (page == 0) {
        if (_dashboard == null &&
            (_dashboardLoading || _dashboardError == null)) {
          return const Center(child: CircularProgressIndicator());
        }
        if (_dashboardError != null && _dashboard == null) {
          return ErrorState(
            title: 'Cuisine indisponible',
            detail: _dashboardError!,
            onRetry: _refreshDashboard,
          );
        }
      }
    }
    if (widget.api != null &&
        _scope?.hasAccess == true &&
        _scope?.selectedId == null &&
        [0, 1, 2, 3, 5, 9].contains(page)) {
      return Column(
        children: [
          const Padding(
            padding: EdgeInsets.all(10),
            child: Text(
              'Vue globale : consultation uniquement. Choisis une cuisine pour modifier ses données.',
            ),
          ),
          Expanded(child: _pageFor(page)),
        ],
      );
    }
    return _pageFor(page);
  }

  void _showNotifications() {
    if (!widget.demoMode) {
      if (widget.api == null) return;
      showDialog<void>(
        context: context,
        builder: (_) => LiveNotificationsDialog(
          api: widget.api!,
          onOrder: _openLiveOrder,
          onChanged: () => _live?.refresh(),
        ),
      );
      return;
    }
    _showDemoNotifications();
  }

  void _showDemoNotifications() => showDialog<void>(
    context: context,
    builder: (context) => const AlertDialog(
      title: Text('Notifications'),
      content: Text(
        '3 alertes opérationnelles : stock de gingembre bas, 1 remboursement à valider et 2 documents livreurs à vérifier.',
      ),
    ),
  );

  Future<void> _askSearch() async {
    final query = await showDialog<String>(
      context: context,
      builder: (_) => const TextPromptDialog(
        title: 'Rechercher une commande',
        label: 'Client, téléphone ou quartier',
        action: 'Rechercher',
        minLength: 1,
        multiline: false,
      ),
    );
    if (mounted && query != null) _showSearch(query);
  }

  void _showSearch(String query) {
    if (!widget.demoMode) {
      if (widget.api == null || _scope?.hasAccess != true) return;
      showDialog<void>(
        context: context,
        builder: (_) => LiveOrderSearchDialog(
          api: widget.api!,
          query: query,
          onOrder: _openLiveOrder,
        ),
      );
      return;
    }
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Résultats pour « $query »'),
        content: SizedBox(
          width: 420,
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                leading: const Icon(Icons.shopping_bag_outlined),
                title: const Text('#MD-2048'),
                subtitle: const Text('Commande · Afi Kossi'),
                onTap: () {
                  Navigator.pop(context);
                  goTo(1);
                },
              ),
              ListTile(
                leading: const Icon(Icons.storefront_outlined),
                title: const Text('MIADOUNOU Lomé Centre'),
                subtitle: const Text('Cuisine · Tokoin'),
                onTap: () {
                  Navigator.pop(context);
                  goTo(6);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class PageFrame extends StatelessWidget {
  const PageFrame({
    required this.title,
    required this.subtitle,
    required this.child,
    this.actions = const [],
    super.key,
  });
  final String title;
  final String subtitle;
  final Widget child;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 720;
    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 5),
        Text(subtitle, style: const TextStyle(color: Color(0xFF667085))),
      ],
    );
    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(
        horizontal: MediaQuery.sizeOf(context).width < 700 ? 16 : 30,
        vertical: 26,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (compact) ...[
            titleBlock,
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 16),
              Wrap(spacing: 8, runSpacing: 8, children: actions),
            ],
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: titleBlock),
                if (actions.isNotEmpty)
                  Flexible(
                    child: Align(
                      alignment: Alignment.topRight,
                      child: Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 8,
                        runSpacing: 8,
                        children: actions,
                      ),
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 24),
          child,
        ],
      ),
    );
  }
}

class StatCard extends StatelessWidget {
  const StatCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    this.trend,
    super.key,
  });
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final String? trend;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: color),
              ),
              const SizedBox(width: 13),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      color: Colors.blueGrey.shade500,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    value,
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 22,
                    ),
                  ),
                  if (trend != null)
                    Text(
                      trend!,
                      style: TextStyle(
                        color: color,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class DashboardPage extends StatelessWidget {
  const DashboardPage({
    required this.store,
    required this.goTo,
    this.dashboard,
    this.demoMode = false,
    this.onRefresh,
    this.refreshing = false,
    this.error,
    this.periodPreset = 'today',
    this.onPeriodChanged,
    super.key,
  });
  final AdminStore store;
  final ValueChanged<int> goTo;
  final AdminDashboardSnapshot? dashboard;
  final bool demoMode;
  final Future<void> Function()? onRefresh;
  final bool refreshing;
  final String? error;
  final String periodPreset;
  final ValueChanged<String>? onPeriodChanged;

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 760;
    final remote = dashboard;
    return PageFrame(
      title: demoMode
          ? 'Bonjour Jean'
          : 'Bonjour ${remote == null ? 'Administrateur' : 'équipe'}',
      subtitle: remote == null
          ? 'Les données du Core API ne sont pas disponibles.'
          : remote.period?.label ?? 'Période non fournie par le Core API',
      actions: [
        if (onPeriodChanged != null)
          DropdownButton<String>(
            value: periodPreset,
            onChanged: refreshing
                ? null
                : (value) {
                    if (value != null) onPeriodChanged!(value);
                  },
            items: const [
              DropdownMenuItem(value: 'today', child: Text('Jour métier')),
              DropdownMenuItem(value: '7d', child: Text('7 jours')),
              DropdownMenuItem(value: '30d', child: Text('30 jours')),
              DropdownMenuItem(value: '90d', child: Text('90 jours')),
            ],
          ),
        if (onRefresh != null)
          OutlinedButton.icon(
            onPressed: refreshing ? null : onRefresh,
            icon: const Icon(Icons.refresh),
            label: const Text('Actualiser'),
          ),
        FilledButton.icon(
          onPressed: () => goTo(1),
          icon: const Icon(Icons.visibility_outlined, size: 18),
          label: const Text('Voir les commandes'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (error != null)
            Text(
              'Données non actualisées : $error',
              style: const TextStyle(color: Color(0xFFD94A55)),
            ),
          if (refreshing) const LinearProgressIndicator(),
          if (remote != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                reportSync(remote.generatedAt),
                style: const TextStyle(color: Color(0xFF667085), fontSize: 12),
              ),
            ),
          GridView.count(
            crossAxisCount: narrow ? 2 : 4,
            crossAxisSpacing: 14,
            mainAxisSpacing: 14,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: narrow ? 1.35 : 1.55,
            children: [
              StatCard(
                label: 'Valeur commandes payées',
                value: remote == null ? '—' : formatXof(remote.grossRevenue),
                icon: Icons.payments_outlined,
                color: const Color(0xFF16865D),
                trend: remote == null
                    ? 'En attente du Core API'
                    : 'Avant remboursements',
              ),
              StatCard(
                label: 'Commandes créées',
                value: remote == null ? '—' : '${remote.orders}',
                icon: Icons.shopping_bag_outlined,
                color: const Color(0xFF6D5CE7),
                trend: remote == null
                    ? 'En attente du Core API'
                    : 'Période affichée',
              ),
              StatCard(
                label: 'Panier moyen',
                value: remote == null ? '—' : formatXof(remote.averageBasket),
                icon: Icons.shopping_cart_outlined,
                color: const Color(0xFFF45D3B),
                trend: remote == null
                    ? 'En attente du Core API'
                    : 'Période affichée',
              ),
              StatCard(
                label: 'Production en cours',
                value: remote == null ? '—' : '${remote.pendingProduction}',
                icon: Icons.timer_outlined,
                color: const Color(0xFFF59E0B),
                trend: remote == null
                    ? 'En attente du Core API'
                    : 'Tickets KDS',
              ),
            ],
          ),
          const SizedBox(height: 18),
          LayoutBuilder(
            builder: (context, constraints) => Flex(
              direction: constraints.maxWidth > 980
                  ? Axis.horizontal
                  : Axis.vertical,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: constraints.maxWidth > 980 ? 3 : 0,
                  child: _revenueCard(context),
                ),
                if (constraints.maxWidth > 980)
                  const SizedBox(width: 18)
                else
                  const SizedBox(height: 18),
                Expanded(
                  flex: constraints.maxWidth > 980 ? 2 : 0,
                  child: _incidentsCard(context),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          _recentOrders(context),
        ],
      ),
    );
  }

  Widget _revenueCard(BuildContext context) {
    final remote = dashboard;
    if (remote != null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Valeur des commandes payées',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              Text(
                formatXof(remote.grossRevenue),
                style: const TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 26,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '${remote.paidOrders ?? '—'} commande(s) payée(s) · panier moyen ${formatXof(remote.averageBasket)}',
                style: const TextStyle(color: Color(0xFF667085)),
              ),
              const SizedBox(height: 18),
              const Divider(),
              const SizedBox(height: 10),
              const Text(
                'Valeur des commandes créées sur la période, payées et non annulées, avant remboursements. Ce montant n’est pas un encaissement.',
                style: TextStyle(fontSize: 12, color: Color(0xFF98A2B3)),
              ),
            ],
          ),
        ),
      );
    }
    if (!demoMode) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(22),
          child: Text('Données du Core API indisponibles.'),
        ),
      );
    }
    const values = <double>[.55, .72, .48, .82, .68, .96, .62];
    const labels = <String>['Lun', 'Mar', 'Mer', 'Jeu', 'Ven', 'Sam', 'Dim'];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Expanded(
                  child: Text(
                    'Performance de la semaine',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
                Text(
                  '01–07 oct. 2026',
                  style: TextStyle(fontSize: 12, color: Color(0xFF667085)),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Text(
              '2 734 500 F',
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 26),
            ),
            const SizedBox(height: 20),
            SizedBox(
              height: 165,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  for (var index = 0; index < values.length; index++)
                    Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: FractionallySizedBox(
                              heightFactor: values[index],
                              child: Container(
                                width: 26,
                                decoration: const BoxDecoration(
                                  color: Color(0xFFF45D3B),
                                  borderRadius: BorderRadius.vertical(
                                    top: Radius.circular(7),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          labels[index],
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF98A2B3),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _incidentsCard(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'À surveiller',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 15),
          _incident(
            Icons.inventory_2_outlined,
            'Stock faible',
            dashboard == null
                ? 'Données indisponibles'
                : '${dashboard!.lowStock} ingrédient(s) à réapprovisionner',
            const Color(0xFFF59E0B),
          ),
          _incident(
            Icons.soup_kitchen_outlined,
            'Production',
            dashboard == null
                ? 'Données indisponibles'
                : '${dashboard!.pendingProduction} ticket(s) en cours',
            const Color(0xFF6D5CE7),
          ),
          if (dashboard?.catalog != null) ...[
            for (final alert in dashboard!.catalog!.alerts)
              _incident(
                alert.severity == 'warning'
                    ? Icons.warning_amber_outlined
                    : Icons.info_outline,
                'Catalogue',
                alert.label,
                alert.severity == 'warning'
                    ? const Color(0xFFF59E0B)
                    : const Color(0xFF6D5CE7),
              ),
            _incident(
              Icons.receipt_long_outlined,
              'Commandes de la période',
              '${dashboard!.ordersByStatus['CREATED'] ?? 0} en attente · ${dashboard!.ordersByStatus['CONFIRMED'] ?? 0} confirmées · ${dashboard!.ordersByProduction['READY'] ?? 0} préparées · ${dashboard!.ordersByDelivery['DELIVERED'] ?? 0} livrées',
              const Color(0xFF2583D8),
            ),
            _incident(
              Icons.sync_outlined,
              'Dernière synchronisation',
              dashboard!.lastSyncAt == null
                  ? 'Aucun événement publié'
                  : _dashboardDate(dashboard!.lastSyncAt!),
              const Color(0xFF16865D),
            ),
            _incident(
              Icons.restaurant_menu_outlined,
              'Catalogue',
              '${dashboard!.catalog!.total} produits · ${dashboard!.catalog!.categories} catégories · ${dashboard!.catalog!.active} actifs · ${dashboard!.catalog!.availableNow} disponibles · ${dashboard!.catalog!.configurable} configurables · ${dashboard!.catalog!.draft} brouillons · ${dashboard!.catalog!.archived} archivés · ${dashboard!.catalog!.categories} catégories',
              const Color(0xFF16865D),
            ),
            if (dashboard!.catalog!.stockStates.isNotEmpty)
              _incident(
                Icons.inventory_outlined,
                'Stock produits',
                dashboard!.catalog!.stockStates.entries
                    .map(
                      (e) =>
                          '${e.value} ${stockStateLabel(e.key).toLowerCase()}',
                    )
                    .join(' · '),
                const Color(0xFF16865D),
              ),
            _incident(
              Icons.health_and_safety_outlined,
              'Allergènes',
              '${dashboard!.catalog!.allergensVerified} vérifiés · ${dashboard!.catalog!.allergensUnverified} non vérifiés (produits actifs)',
              const Color(0xFF16865D),
            ),
          ],
          if (dashboard == null)
            _incident(
              Icons.cloud_off_outlined,
              'Core API',
              'Aucune donnée chargée',
              const Color(0xFFD94A55),
            ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => goTo(5),
              child: const Text('Ouvrir les stocks'),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _incident(
    IconData icon,
    String title,
    String detail,
    Color color,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 15),
    child: Row(
      children: [
        Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: color.withValues(alpha: .12),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 18, color: color),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
              Text(
                detail,
                style: const TextStyle(fontSize: 12, color: Color(0xFF667085)),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _recentOrders(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Commandes récentes',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
                TextButton(
                  onPressed: () => goTo(1),
                  child: const Text('Voir tout'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (dashboard != null)
              for (final order in dashboard!.recentOrders.take(4))
                OrderRow(order: _toAdminOrder(order), compact: true)
            else if (demoMode)
              for (final order in store.orders.take(4))
                OrderRow(order: order, compact: true)
            else
              const EmptyState(
                icon: Icons.cloud_off_outlined,
                message: 'Aucune commande chargée depuis le Core API.',
              ),
          ],
        ),
      ),
    );
  }
}

class OrderRow extends StatelessWidget {
  const OrderRow({
    required this.order,
    this.compact = false,
    this.onTap,
    super.key,
  });
  final AdminOrder order;
  final bool compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(12),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          CircleAvatar(
            radius: 19,
            backgroundColor: const Color(0xFFFFE9E3),
            child: Text(
              order.customer.substring(0, 1),
              style: const TextStyle(
                color: Color(0xFFF45D3B),
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  order.id,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                Text(
                  order.customer,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF667085),
                  ),
                ),
              ],
            ),
          ),
          if (!compact)
            Expanded(
              child: Text(order.items, style: const TextStyle(fontSize: 13)),
            ),
          if (!compact)
            Expanded(
              child: Text(
                order.zone,
                style: const TextStyle(fontSize: 13, color: Color(0xFF667085)),
              ),
            ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${order.total.toStringAsFixed(0)} F',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              StatusPill(status: order.status),
            ],
          ),
          const SizedBox(width: 8),
          const Icon(Icons.chevron_right, color: Color(0xFF98A2B3)),
        ],
      ),
    ),
  );
}

AdminOrder _toAdminOrder(AdminDashboardOrder order) => AdminOrder(
  id: order.id,
  customer: order.customer,
  items: order.items,
  total: order.total.toDouble(),
  time: order.createdAt?.toLocal().toString().substring(0, 16) ?? '—',
  status: switch (order.status) {
    'COMPLETED' => OrderStatus.delivered,
    'CANCELED' => OrderStatus.cancelled,
    'FULFILLING' => OrderStatus.delivering,
    'CONFIRMED' => OrderStatus.preparing,
    _ => OrderStatus.newOrder,
  },
  zone: 'Cuisine assignée',
);

class StatusPill extends StatelessWidget {
  const StatusPill({required this.status, super.key});
  final OrderStatus status;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: status.color.withValues(alpha: .11),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      status.label,
      style: TextStyle(
        color: status.color,
        fontWeight: FontWeight.w800,
        fontSize: 11,
      ),
    ),
  );
}

class LabelPill extends StatelessWidget {
  const LabelPill({required this.label, required this.color, super.key});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .11),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      label,
      style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 11),
    ),
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState({required this.icon, required this.message, super.key});
  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(36),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 32, color: const Color(0xFF98A2B3)),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF667085)),
            ),
          ],
        ),
      ),
    ),
  );
}

class ErrorState extends StatelessWidget {
  const ErrorState({
    required this.title,
    required this.detail,
    this.onRetry,
    super.key,
  });
  final String title;
  final String detail;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Card(
    color: const Color(0xFFFFF7ED),
    child: Padding(
      padding: const EdgeInsets.all(22),
      child: Row(
        children: [
          const Icon(
            Icons.cloud_off_outlined,
            color: Color(0xFFD97706),
            size: 30,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  detail,
                  style: const TextStyle(
                    color: Color(0xFF667085),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          if (onRetry != null)
            OutlinedButton(onPressed: onRetry, child: const Text('Réessayer')),
        ],
      ),
    ),
  );
}

class PermissionState extends StatelessWidget {
  const PermissionState({required this.title, required this.detail, super.key});
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFFF8FAFC),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFFE5E7EB)),
    ),
    child: Row(
      children: [
        const Icon(Icons.lock_outline, color: Color(0xFF98A2B3)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 3),
              Text(
                detail,
                style: const TextStyle(color: Color(0xFF667085), fontSize: 12),
              ),
            ],
          ),
        ),
        const LabelPill(label: 'Accès limité', color: Color(0xFF98A2B3)),
      ],
    ),
  );
}

class OrdersPage extends StatefulWidget {
  const OrdersPage({
    required this.store,
    this.api,
    this.role,
    this.initialSearch,
    this.demoMode = false,
    super.key,
  });
  final AdminStore store;
  final AdminApiClient? api;
  final String? role;
  final String? initialSearch;
  final bool demoMode;
  @override
  State<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends State<OrdersPage> {
  String filter = 'Toutes';
  String query = '';
  final filters = const [
    'Toutes',
    'Nouvelles',
    'En préparation',
    'Prêtes',
    'En livraison',
    'Terminées',
    'Problèmes',
  ];

  @override
  Widget build(BuildContext context) {
    if (widget.api != null) {
      return RemoteOrdersPage(
        api: widget.api!,
        role: widget.role,
        initialSearch: widget.initialSearch,
      );
    }
    final shown = widget.store.orders.where((order) {
      final matchesQuery =
          query.isEmpty ||
          '${order.id} ${order.customer} ${order.zone} ${order.items} '
                  '${order.customization}'
              .toLowerCase()
              .contains(query.toLowerCase());
      final matchesFilter =
          filter == 'Toutes' ||
          (filter == 'Nouvelles' && order.status == OrderStatus.newOrder) ||
          (filter == 'En préparation' &&
              order.status == OrderStatus.preparing) ||
          (filter == 'Prêtes' && order.status == OrderStatus.ready) ||
          (filter == 'En livraison' &&
              order.status == OrderStatus.delivering) ||
          (filter == 'Terminées' &&
              (order.status == OrderStatus.delivered ||
                  order.status == OrderStatus.cancelled)) ||
          (filter == 'Problèmes' &&
              order.productionStage == ProductionStage.issue);
      return matchesQuery && matchesFilter;
    }).toList();
    return PageFrame(
      title: 'Commandes',
      subtitle:
          '${widget.store.orders.length} commandes synchronisées · mise à jour il y a quelques secondes',
      actions: [
        OutlinedButton.icon(
          onPressed: () =>
              _snack(context, 'Export CSV simulé prêt à télécharger'),
          icon: const Icon(Icons.download_outlined, size: 18),
          label: const Text('Exporter'),
        ),
      ],
      child: Column(
        children: [
          TextField(
            onChanged: (value) => setState(() => query = value),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Rechercher par référence, client ou zone…',
            ),
          ),
          const SizedBox(height: 16),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final item in filters)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(item),
                      selected: filter == item,
                      onSelected: (_) => setState(() => filter = item),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 15),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Column(
                children: [
                  if (shown.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(28),
                      child: Column(
                        children: [
                          Icon(
                            Icons.search_off_rounded,
                            size: 30,
                            color: Color(0xFF98A2B3),
                          ),
                          SizedBox(height: 8),
                          Text(
                            'Aucune commande ne correspond aux filtres',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Color(0xFF667085)),
                          ),
                        ],
                      ),
                    )
                  else
                    for (final order in shown)
                      OrderRow(
                        order: order,
                        onTap: () => _details(context, order),
                      ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _details(BuildContext context, AdminOrder order) => showDialog<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: Text('${order.id} · ${order.customer}'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  order.items,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 5),
                Text(
                  order.customization,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF667085),
                  ),
                ),
                if (order.allergens.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Allergènes connus : ${order.allergens.join(' · ')}',
                    style: const TextStyle(
                      color: Color(0xFFD94A55),
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    StatusPill(status: order.status),
                    LabelPill(
                      label: 'Paiement · ${order.paymentStatus.label}',
                      color: order.paymentStatus.color,
                    ),
                    LabelPill(
                      label: order.productionStage.label,
                      color: order.productionStage.color,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text('Zone : ${order.zone}'),
                Text('Total : ${order.total.toStringAsFixed(0)} F'),
                if (order.driver != null) Text('Livreur : ${order.driver}'),
                const SizedBox(height: 16),
                DropdownButtonFormField<OrderStatus>(
                  initialValue: order.status,
                  decoration: const InputDecoration(
                    labelText: 'État de la commande',
                  ),
                  items: [
                    for (final status in OrderStatus.values)
                      DropdownMenuItem(
                        value: status,
                        child: Text(status.label),
                      ),
                  ],
                  onChanged: (status) {
                    if (status != null) {
                      widget.store.updateOrder(order, status);
                      setDialogState(() {});
                    }
                  },
                ),
                const SizedBox(height: 18),
                const Text(
                  'Historique des états',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                for (final event in order.history)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(
                      Icons.timeline_rounded,
                      size: 18,
                      color: Color(0xFFF45D3B),
                    ),
                    title: Text(
                      event.label,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    subtitle: Text(event.detail),
                    trailing: Text(
                      event.time,
                      style: const TextStyle(
                        color: Color(0xFF98A2B3),
                        fontSize: 10,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          if (order.status != OrderStatus.cancelled &&
              order.status != OrderStatus.delivered)
            TextButton.icon(
              onPressed: () => _confirmCancel(context, order),
              icon: const Icon(Icons.cancel_outlined),
              label: const Text('Annuler'),
            ),
          TextButton.icon(
            onPressed: () {
              Navigator.pop(context);
              _snack(
                context,
                'Demande de remboursement créée pour ${order.id}',
              );
            },
            icon: const Icon(Icons.currency_exchange),
            label: const Text('Simuler un remboursement'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fermer'),
          ),
        ],
      ),
    ),
  );

  void _confirmCancel(BuildContext context, AdminOrder order) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Annuler ${order.id} ?'),
        content: const Text(
          'Cette action est simulée et sera ajoutée à l’historique de la commande.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Retour'),
          ),
          FilledButton(
            onPressed: () {
              widget.store.updateOrder(order, OrderStatus.cancelled);
              Navigator.pop(dialogContext);
              Navigator.pop(context);
              _snack(context, '${order.id} a été annulée en démo');
            },
            child: const Text('Confirmer'),
          ),
        ],
      ),
    );
  }
}

class RemoteOrdersPage extends StatefulWidget {
  const RemoteOrdersPage({
    required this.api,
    this.role,
    this.initialSearch,
    super.key,
  });
  final AdminApiClient api;
  final String? role;
  final String? initialSearch;

  @override
  State<RemoteOrdersPage> createState() => _RemoteOrdersPageState();
}

class _RemoteOrdersPageState extends State<RemoteOrdersPage> {
  late final AdminOrdersController controller;
  bool get _canAct =>
      mounted &&
      !controller.mutating &&
      controller.isCurrentContext &&
      widget.api.kitchenScope.canMutate;
  String filter = 'Toutes';
  static const views = {
    'Toutes': '',
    'Nouvelles': 'new',
    'En préparation': 'preparing',
    'Prêtes': 'ready',
    'En livraison': 'delivering',
    'Terminées': 'closed',
    'Problèmes': 'problems',
  };
  final filters = const [
    'Toutes',
    'Nouvelles',
    'En préparation',
    'Prêtes',
    'En livraison',
    'Terminées',
    'Problèmes',
  ];

  @override
  void initState() {
    super.initState();
    controller = AdminOrdersController(widget.api)
      ..load(search: widget.initialSearch);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) {
      final orders = controller.items
          .map(_toAdminOrderRecord)
          .toList(growable: false);
      return PageFrame(
        title: 'Commandes',
        subtitle: controller.loading
            ? 'Chargement des commandes…'
            : '${controller.total} commandes Core API · données serveur',
        actions: [
          OutlinedButton.icon(
            onPressed: controller.loading ? null : () => controller.load(),
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('Actualiser'),
          ),
        ],
        child: Column(
          children: [
            TextField(
              onChanged: controller.searchChanged,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'UUID complet, client, téléphone ou zone…',
              ),
            ),
            const SizedBox(height: 16),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final item in filters)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(item),
                        selected: filter == item,
                        onSelected: (_) {
                          setState(() => filter = item);
                          controller.filterChanged(views[item]!);
                        },
                      ),
                    ),
                ],
              ),
            ),
            if (filter == 'Problèmes')
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'Paiement échoué ou livraison en échec / retour requis.',
                ),
              ),
            const SizedBox(height: 15),
            if (controller.loading && controller.items.isEmpty)
              const Padding(
                padding: EdgeInsets.all(40),
                child: CircularProgressIndicator(),
              )
            else if (controller.error != null && controller.items.isEmpty)
              ErrorState(
                title: 'Commandes indisponibles',
                detail: controller.error!,
                onRetry: controller.load,
              )
            else
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: orders.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.all(28),
                          child: Column(
                            children: [
                              Icon(
                                Icons.search_off_rounded,
                                size: 30,
                                color: Color(0xFF98A2B3),
                              ),
                              SizedBox(height: 8),
                              Text(
                                'Aucune commande dans ce périmètre ou pour ces filtres',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Color(0xFF667085)),
                              ),
                            ],
                          ),
                        )
                      : Column(
                          children: [
                            for (final order in orders)
                              OrderRow(
                                order: order,
                                onTap: () => _details(context, order),
                              ),
                          ],
                        ),
                ),
              ),
            AdminPaginationBar(
              query: controller.query,
              shown: orders.length,
              loading: controller.loading,
              error: controller.error,
              onPage: controller.goToPage,
            ),
            if (controller.error != null && controller.items.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  controller.error!,
                  style: const TextStyle(color: Color(0xFFD94A55)),
                ),
              ),
          ],
        ),
      );
    },
  );

  Future<void> _details(BuildContext context, AdminOrder order) async {
    AdminOrderDetail detail;
    try {
      detail = await controller.detail(order.id);
    } catch (exception) {
      if (context.mounted) {
        _snack(
          context,
          exception is AdminApiException
              ? exception.message
              : 'Détail commande indisponible',
        );
      }
      return;
    }
    if (!context.mounted || !controller.isCurrentContext) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        var current = detail;
        var busy = false;
        String? error;
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final refundable = _refundableAmount(current);
            final canCancel = _canAct && _canCancel(current);
            final canRefund =
                _canAct &&
                widget.role?.toUpperCase() == 'ADMIN' &&
                refundable > 0;
            return AlertDialog(
              title: Text('${current.order.id} · ${current.order.customer}'),
              content: SizedBox(
                width: 650,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      PreparationDetails(
                        items: current.order.orderedItems,
                        instructions: current.order.instructions,
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          LabelPill(
                            label: 'Commande · ${current.order.status}',
                            color: const Color(0xFFF45D3B),
                          ),
                          LabelPill(
                            label: 'Paiement · ${current.order.paymentStatus}',
                            color: const Color(0xFF16865D),
                          ),
                          LabelPill(
                            label:
                                'Production · ${current.order.productionStatus}',
                            color: const Color(0xFF6D5CE7),
                          ),
                          LabelPill(
                            label: 'Livraison · ${current.deliveryStatus}',
                            color: const Color(0xFFEAA238),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text('Client : ${current.order.customer}'),
                      if (current.customerPhone.isNotEmpty)
                        Text('Téléphone : ${current.customerPhone}'),
                      Text('Zone : ${current.order.zone}'),
                      if (current.deliveryId != null &&
                          widget.api.allows('dispatch.read'))
                        TextButton.icon(
                          onPressed: busy || !controller.isCurrentContext
                              ? null
                              : () => showDialog<void>(
                                  context: context,
                                  builder: (_) => DispatchDetail(
                                    api: widget.api,
                                    id: current.deliveryId!,
                                  ),
                                ),
                          icon: const Icon(Icons.local_shipping_outlined),
                          label: const Text('Mission, retrait et incidents'),
                        ),
                      Text('Moyen de paiement : ${current.paymentMethod}'),
                      const SizedBox(height: 12),
                      _orderAmountLine('Sous-total', current.subtotal),
                      _orderAmountLine('Remise', -current.discount),
                      _orderAmountLine('Livraison', current.deliveryFee),
                      _orderAmountLine('Service', current.serviceFee),
                      _orderAmountLine(
                        'Total',
                        current.order.total,
                        bold: true,
                      ),
                      const SizedBox(height: 14),
                      TextButton.icon(
                        onPressed: busy || !controller.isCurrentContext
                            ? null
                            : () => showDialog<void>(
                                context: context,
                                builder: (_) => RecordHistory(
                                  api: widget.api,
                                  id: current.order.id,
                                ),
                              ),
                        icon: const Icon(Icons.history),
                        label: const Text('Chronologie et dossiers associés'),
                      ),
                      if (error != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          error!,
                          style: const TextStyle(color: Color(0xFFD94A55)),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                if (busy)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12),
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                if (canCancel)
                  TextButton(
                    onPressed: busy
                        ? null
                        : () async {
                            final reason = await _reasonDialog(
                              context,
                              'Annuler la commande',
                            );
                            if (reason == null || !_canAct) return;
                            setDialogState(() {
                              busy = true;
                              error = null;
                            });
                            try {
                              await widget.api.cancelOrder(
                                current.order.id,
                                reason,
                              );
                              current = await controller.detail(
                                current.order.id,
                              );
                              await controller.load();
                            } catch (exception) {
                              error = exception is AdminApiException
                                  ? exception.message
                                  : 'Annulation impossible.';
                            }
                            if (mounted) setDialogState(() => busy = false);
                          },
                    child: const Text('Annuler la commande'),
                  ),
                if (canRefund)
                  FilledButton.tonal(
                    onPressed: busy
                        ? null
                        : () async {
                            final draft = await _refundDialog(
                              context,
                              refundable,
                            );
                            if (draft == null || !_canAct) return;
                            setDialogState(() {
                              busy = true;
                              error = null;
                            });
                            try {
                              await widget.api.refundOrder(
                                current.order.id,
                                amount: draft['amount'] as int,
                                reason: draft['reason'] as String,
                              );
                              current = await controller.detail(
                                current.order.id,
                              );
                              await controller.load();
                            } catch (exception) {
                              error = exception is AdminApiException
                                  ? exception.message
                                  : 'Remboursement impossible.';
                            }
                            if (mounted) setDialogState(() => busy = false);
                          },
                    child: Text('Rembourser · ${formatXof(refundable)}'),
                  ),
                TextButton(
                  onPressed: busy ? null : () => Navigator.pop(dialogContext),
                  child: const Text('Fermer'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  bool _canCancel(AdminOrderDetail detail) =>
      ['ADMIN', 'STAFF'].contains(widget.role?.toUpperCase())
      ? ['CREATED', 'CONFIRMED'].contains(detail.order.status) &&
            ['NOT_STARTED', 'QUEUED'].contains(detail.order.productionStatus) &&
            ['UNASSIGNED', 'OFFERED'].contains(detail.deliveryStatus)
      : false;

  int _refundableAmount(AdminOrderDetail detail) {
    if (detail.refundableAmount != null) return detail.refundableAmount!;
    final paid = detail.payments
        .where((payment) => payment['status'] == 'SUCCEEDED')
        .fold<int>(0, (sum, payment) => sum + _intValue(payment['amount']));
    final refunded = detail.refunds
        .where((refund) => !['FAILED', 'CANCELED'].contains(refund['status']))
        .fold<int>(0, (sum, refund) => sum + _intValue(refund['amount']));
    final remaining = paid - refunded;
    return remaining > 0 ? remaining : 0;
  }

  Widget _orderAmountLine(String label, int amount, {bool bold = false}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontWeight: bold ? FontWeight.w800 : FontWeight.w400,
                ),
              ),
            ),
            Text(
              formatXof(amount),
              style: TextStyle(
                fontWeight: bold ? FontWeight.w900 : FontWeight.w600,
              ),
            ),
          ],
        ),
      );

  Future<String?> _reasonDialog(BuildContext context, String title) async {
    final reason = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: reason,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(labelText: 'Motif obligatoire'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Retour'),
          ),
          FilledButton(
            onPressed: () {
              if (reason.text.trim().length < 3) return;
              Navigator.pop(dialogContext, true);
            },
            child: const Text('Confirmer'),
          ),
        ],
      ),
    );
    final value = reason.text.trim();
    reason.dispose();
    return saved == true ? value : null;
  }

  Future<Map<String, Object>?> _refundDialog(
    BuildContext context,
    int maximum,
  ) async {
    final amount = TextEditingController(text: '$maximum');
    final reason = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Créer un remboursement'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: amount,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Montant maximum ${formatXof(maximum)}',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: reason,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'Motif obligatoire'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Retour'),
          ),
          FilledButton(
            onPressed: () {
              final value = int.tryParse(amount.text.trim());
              if (value == null ||
                  value < 1 ||
                  value > maximum ||
                  reason.text.trim().length < 3) {
                return;
              }
              Navigator.pop(dialogContext, true);
            },
            child: const Text('Confirmer'),
          ),
        ],
      ),
    );
    final parsed = int.tryParse(amount.text.trim());
    final reasonValue = reason.text.trim();
    amount.dispose();
    reason.dispose();
    if (saved != true || parsed == null) return null;
    return {'amount': parsed, 'reason': reasonValue};
  }
}

AdminOrder _toAdminOrderRecord(AdminOrderRecord order) => AdminOrder(
  id: order.id,
  customer: order.customer,
  items: order.items,
  total: order.total.toDouble(),
  time: order.createdAt?.toLocal().toString().substring(0, 16) ?? '—',
  status: _adminOrderStatus(order),
  zone: order.zone,
  customization: order.instructions.isEmpty
      ? 'Configuration standard'
      : order.instructions,
  paymentStatus: _adminPaymentStatus(order.paymentStatus),
  productionStage: _adminProductionStage(order.productionStatus),
);

OrderStatus _adminOrderStatus(AdminOrderRecord order) {
  if (order.status == 'CANCELED') return OrderStatus.cancelled;
  if (order.status == 'COMPLETED') return OrderStatus.delivered;
  if (['PICKED_UP', 'TO_DROPOFF', 'ARRIVED'].contains(order.deliveryStatus)) {
    return OrderStatus.delivering;
  }
  if (order.productionStatus == 'READY') return OrderStatus.ready;
  if (order.productionStatus == 'PREPARING') return OrderStatus.preparing;
  return OrderStatus.newOrder;
}

PaymentStatus _adminPaymentStatus(String status) => switch (status) {
  'SUCCEEDED' || 'PARTIALLY_REFUNDED' => PaymentStatus.confirmed,
  'REFUNDED' => PaymentStatus.refunded,
  'FAILED' || 'CANCELED' => PaymentStatus.failed,
  _ => PaymentStatus.pending,
};

ProductionStage _adminProductionStage(String status) => switch (status) {
  'READY' => ProductionStage.ready,
  'PREPARING' => ProductionStage.preparing,
  'QUEUED' => ProductionStage.queued,
  _ => ProductionStage.newOrder,
};

class KitchenPage extends StatelessWidget {
  const KitchenPage({
    required this.store,
    this.api,
    this.demoMode = false,
    super.key,
  });
  final AdminStore store;
  final AdminApiClient? api;
  final bool demoMode;

  @override
  Widget build(BuildContext context) {
    if (api != null) return RemoteKitchenPage(api: api!);
    final columns = {
      ProductionStage.newOrder: <AdminOrder>[],
      ProductionStage.queued: <AdminOrder>[],
      ProductionStage.preparing: <AdminOrder>[],
      ProductionStage.ready: <AdminOrder>[],
      ProductionStage.issue: <AdminOrder>[],
    };
    for (final order in store.orders) {
      if (order.status == OrderStatus.delivering ||
          order.status == OrderStatus.delivered ||
          order.status == OrderStatus.cancelled) {
        continue;
      }
      columns[order.productionStage]!.add(order);
    }
    return PageFrame(
      title: 'Kitchen Display System',
      subtitle: 'Suivez chaque étape de production · les commandes sont partagées avec le poste Commandes',
      actions: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFFE8F7EF),
            borderRadius: BorderRadius.circular(20),
          ),
          child: const Row(
            children: [
              Icon(Icons.circle, size: 8, color: Color(0xFF16865D)),
              SizedBox(width: 7),
              Text(
                'Cuisine ouverte',
                style: TextStyle(
                  color: Color(0xFF16865D),
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ],
      child: LayoutBuilder(
        builder: (context, constraints) {
          final count = constraints.maxWidth > 1280
              ? 5
              : constraints.maxWidth > 900
              ? 3
              : constraints.maxWidth > 620
              ? 2
              : 1;
          return GridView.count(
            crossAxisCount: count,
            crossAxisSpacing: 14,
            mainAxisSpacing: 14,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: count == 1
                ? 1.35
                : count == 2
                ? .9
                : .72,
            children: [
              for (final stage in [
                ProductionStage.newOrder,
                ProductionStage.queued,
                ProductionStage.preparing,
                ProductionStage.ready,
                ProductionStage.issue,
              ])
                _kdsColumn(context, stage, columns[stage]!),
            ],
          );
        },
      ),
    );
  }

  Widget _kdsColumn(
    BuildContext context,
    ProductionStage stage,
    List<AdminOrder> orders,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: stage.color,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    stage.label,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                Text(
                  '${orders.length}',
                  style: TextStyle(
                    color: stage.color,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
            const Divider(height: 25),
            Expanded(
              child: orders.isEmpty
                  ? const Center(
                      child: Text(
                        'Aucune commande',
                        style: TextStyle(color: Color(0xFF98A2B3)),
                      ),
                    )
                  : ListView(
                      children: [
                        for (final order in orders)
                          Card(
                            color: const Color(0xFFF9FAFB),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          order.id,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        order.time,
                                        style: const TextStyle(
                                          color: Color(0xFF98A2B3),
                                          fontSize: 10,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    order.items,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    order.customization,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Color(0xFF667085),
                                      fontSize: 11,
                                    ),
                                  ),
                                  if (order.allergens.isNotEmpty) ...[
                                    const SizedBox(height: 7),
                                    Row(
                                      children: [
                                        const Icon(
                                          Icons.warning_amber_rounded,
                                          size: 14,
                                          color: Color(0xFFD94A55),
                                        ),
                                        const SizedBox(width: 4),
                                        Expanded(
                                          child: Text(
                                            'Allergènes : ${order.allergens.join(' · ')}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Color(0xFFD94A55),
                                              fontSize: 10,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                  const SizedBox(height: 9),
                                  Text(
                                    order.customer,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFF667085),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  if (stage == ProductionStage.issue)
                                    SizedBox(
                                      width: double.infinity,
                                      child: FilledButton.tonal(
                                        onPressed: () =>
                                            store.advanceProduction(order),
                                        child: const Text('Reprendre'),
                                      ),
                                    )
                                  else if (stage != ProductionStage.ready)
                                    SizedBox(
                                      width: double.infinity,
                                      child: FilledButton.tonal(
                                        onPressed: () =>
                                            store.advanceProduction(order),
                                        child: Text(_actionLabel(stage)),
                                      ),
                                    )
                                  else
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: IconButton(
                                        tooltip: 'Signaler un problème',
                                        onPressed: () =>
                                            store.reportProductionIssue(order),
                                        icon: const Icon(
                                          Icons.report_problem_outlined,
                                          size: 18,
                                          color: Color(0xFFD94A55),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  String _actionLabel(ProductionStage stage) => switch (stage) {
    ProductionStage.newOrder => 'Prendre en charge',
    ProductionStage.queued => 'Démarrer',
    ProductionStage.preparing => 'Contrôler',
    ProductionStage.ready => 'Disponible',
    ProductionStage.issue => 'Reprendre',
  };
}

class RemoteKitchenPage extends StatefulWidget {
  const RemoteKitchenPage({required this.api, super.key});
  final AdminApiClient api;

  @override
  State<RemoteKitchenPage> createState() => _RemoteKitchenPageState();
}

class _RemoteKitchenPageState extends State<RemoteKitchenPage>
    with WidgetsBindingObserver {
  late final AdminKdsController controller;
  late final KitchenRealtime realtime;
  Timer? _poll, _invalidate;
  bool _connected = false, _foreground = true;
  String _station = '';
  bool _blockedOnly = false;
  void _refresh() {
    if (!mounted || !_foreground || !controller.isCurrentContext) return;
    realtime.sync();
    if (!controller.busy) widget.api.liveVersion.value++;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    realtime.pause(!_foreground);
    if (_foreground) _refresh();
  }

  @override
  void initState() {
    super.initState();
    controller = AdminKdsController(widget.api)..load();
    WidgetsBinding.instance.addObserver(this);
    realtime = KitchenRealtime(
      widget.api,
      onChanged: () {
        _invalidate?.cancel();
        _invalidate = Timer(const Duration(milliseconds: 250), _refresh);
      },
      onConnection: (value) {
        if (mounted) {
          setState(() {
            _connected = value;
          });
        }
      },
    );
    realtime.sync();
    _poll = Timer.periodic(const Duration(seconds: 30), (_) => _refresh());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _invalidate?.cancel();
    realtime.dispose();
    WidgetsBinding.instance.removeObserver(this);
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) {
      final grouped = <String, List<AdminKdsTicket>>{
        'QUEUED': [],
        'PREPARING': [],
        'READY': [],
      };
      final stations =
          controller.items
              .expand((t) => t.lines)
              .map((l) => l['station'] as String? ?? '')
              .where((s) => s.isNotEmpty)
              .toSet()
              .toList()
            ..sort();
      for (final ticket in controller.items) {
        if (_station.isNotEmpty &&
            !ticket.lines.any((l) => l['station'] == _station)) {
          continue;
        }
        if (_blockedOnly && !ticket.lines.any((l) => l['state'] == 'BLOCKED')) {
          continue;
        }
        grouped[ticket.status]?.add(ticket);
      }
      return PageFrame(
        title: 'Kitchen Display System',
        subtitle: controller.busy
            ? 'Chargement du KDS…'
            : '${controller.total} tickets · suivi de préparation',
        actions: [
          OutlinedButton.icon(
            onPressed: controller.busy ? null : controller.load,
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('Actualiser'),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            decoration: BoxDecoration(
              color: _connected
                  ? const Color(0xFFE8F7EF)
                  : const Color(0xFFF2F4F7),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.circle,
                  size: 8,
                  color: _connected
                      ? const Color(0xFF16865D)
                      : const Color(0xFF667085),
                ),
                SizedBox(width: 7),
                Flexible(
                  child: Text(
                    _connected
                        ? 'Flux cuisine actif'
                        : 'Actualisation périodique',
                    style: TextStyle(
                      color: _connected
                          ? const Color(0xFF16865D)
                          : const Color(0xFF667085),
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        child: Column(
          children: [
            TextField(
              onChanged: controller.searchChanged,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'UUID complet du ticket / commande ou instruction…',
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final entry in const {
                  '': 'Tous les tickets actifs',
                  'QUEUED': 'À préparer',
                  'PREPARING': 'En préparation',
                  'READY': 'Prêts',
                }.entries)
                  ChoiceChip(
                    label: Text(entry.value),
                    selected: controller.query.filter == entry.key,
                    onSelected: (_) => controller.filterChanged(entry.key),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Tous les postes'),
                  selected: _station.isEmpty,
                  onSelected: (_) => setState(() {
                    _station = '';
                  }),
                ),
                for (final station in {
                  ...stations,
                  if (_station.isNotEmpty) _station,
                })
                  ChoiceChip(
                    label: Text(station),
                    selected: _station == station,
                    onSelected: (_) => setState(() {
                      _station = station;
                    }),
                  ),
                FilterChip(
                  label: const Text('Blocages'),
                  selected: _blockedOnly,
                  onSelected: (v) => setState(() {
                    _blockedOnly = v;
                  }),
                ),
              ],
            ),
            AdminPaginationBar(
              query: controller.query,
              shown: controller.items.length,
              loading: controller.busy,
              error: controller.error,
              onPage: controller.goToPage,
            ),
            const Text(
              'Postes, blocages et compteurs : page affichée. Relecture de secours toutes les 30 s.',
              style: TextStyle(color: Color(0xFF667085), fontSize: 12),
            ),
            const SizedBox(height: 12),
            controller.busy && controller.items.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(40),
                      child: CircularProgressIndicator(),
                    ),
                  )
                : controller.error != null && controller.items.isEmpty
                ? ErrorState(
                    title: 'KDS indisponible',
                    detail: controller.error!,
                    onRetry: controller.load,
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final count = constraints.maxWidth > 1100
                          ? 3
                          : constraints.maxWidth > 700
                          ? 2
                          : 1;
                      return Column(
                        children: [
                          if (controller.error != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Text(
                                controller.error!,
                                style: const TextStyle(
                                  color: Color(0xFFD94A55),
                                ),
                              ),
                            ),
                          if (count == 1) ...[
                            for (final entry in const {
                              'QUEUED': 'À préparer',
                              'PREPARING': 'En préparation',
                              'READY': 'Prêtes',
                            }.entries)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 14),
                                child: _column(
                                  context,
                                  entry.key,
                                  entry.value,
                                  entry.key == 'QUEUED'
                                      ? const Color(0xFF1769A6)
                                      : entry.key == 'PREPARING'
                                      ? const Color(0xFF956000)
                                      : const Color(0xFF16865D),
                                  grouped[entry.key]!,
                                  compact: true,
                                ),
                              ),
                          ] else
                            GridView.count(
                              crossAxisCount: count,
                              crossAxisSpacing: 14,
                              mainAxisSpacing: 14,
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              mainAxisExtent: constraints.maxWidth < 600
                                  ? 600
                                  : 680,
                              children: [
                                _column(
                                  context,
                                  'QUEUED',
                                  'À préparer',
                                  const Color(0xFF1769A6),
                                  grouped['QUEUED']!,
                                ),
                                _column(
                                  context,
                                  'PREPARING',
                                  'En préparation',
                                  const Color(0xFF956000),
                                  grouped['PREPARING']!,
                                ),
                                _column(
                                  context,
                                  'READY',
                                  'Prêtes',
                                  const Color(0xFF16865D),
                                  grouped['READY']!,
                                ),
                              ],
                            ),
                        ],
                      );
                    },
                  ),
          ],
        ),
      );
    },
  );

  Widget _column(
    BuildContext context,
    String status,
    String title,
    Color color,
    List<AdminKdsTicket> tickets, {
    bool compact = false,
  }) => Card(
    color: Colors.white,
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              Text(
                '${tickets.length}',
                style: TextStyle(color: color, fontWeight: FontWeight.w900),
              ),
            ],
          ),
          const Divider(height: 25),
          if (compact) ...[
            if (tickets.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'Aucun ticket',
                  style: TextStyle(color: Color(0xFF667085)),
                ),
              ),
            for (final ticket in tickets)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _ticketCard(context, ticket, color),
              ),
          ] else
            Expanded(
              child: tickets.isEmpty
                  ? const Center(
                      child: Text(
                        'Aucun ticket',
                        style: TextStyle(color: Color(0xFF667085)),
                      ),
                    )
                  : ListView(
                      children: [
                        for (final ticket in tickets)
                          _ticketCard(context, ticket, color),
                      ],
                    ),
            ),
        ],
      ),
    ),
  );

  Widget _ticketCard(
    BuildContext context,
    AdminKdsTicket ticket,
    Color color,
  ) => Card(
    color: const Color(0xFFF9FAFB),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  ticket.orderId,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              Text(
                ticket.createdAt?.toLocal().toString().substring(0, 16) ?? '—',
                style: const TextStyle(color: Color(0xFF667085), fontSize: 10),
              ),
            ],
          ),
          const SizedBox(height: 6),
          PreparationDetails(
            items: ticket.orderedItems,
            instructions: ticket.instructions,
          ),
          const SizedBox(height: 10),
          Text(
            '${ticket.lines.where((l) => l['state'] == 'DONE').length}/${ticket.lines.length} lignes terminées · ${['Normale', 'Haute', 'Urgente'][ticket.priority.clamp(0, 2)]}',
          ),
          if (ticket.lines.any((l) => l['state'] == 'BLOCKED'))
            const Text(
              'Article bloqué',
              style: TextStyle(
                color: Color(0xFFB42318),
                fontWeight: FontWeight.bold,
              ),
            ),
          if (ticket.estimatedReadyAt != null)
            Text('Prête estimée : ${kdsTime(ticket.estimatedReadyAt)}'),
          if (ticket.preparationIssue != null)
            Text(
              ticket.preparationIssue!,
              style: const TextStyle(color: Color(0xFFB42318)),
            ),
          if (ticket.status == 'READY')
            Text(
              ticket.checked
                  ? 'Qualité et emballage enregistrés'
                  : 'Contrôles historiques non renseignés',
            ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton.tonal(
              onPressed: controller.busy ? null : () => _details(ticket),
              child: const Text('Ouvrir le suivi'),
            ),
          ),
        ],
      ),
    ),
  );

  Future<void> _details(AdminKdsTicket ticket) async {
    await showDialog<void>(
      context: context,
      builder: (_) => KdsTicketDetail(api: widget.api, ticketId: ticket.id),
    );
    if (mounted && controller.isCurrentContext) await controller.load();
  }
}

class CatalogPage extends StatefulWidget {
  const CatalogPage({required this.store, this.api, this.kitchenId, super.key});
  final AdminStore store;
  final AdminApiClient? api;
  final String? kitchenId;
  @override
  State<CatalogPage> createState() => _CatalogPageState();
}

class _CatalogPageState extends State<CatalogPage> {
  String category = 'Tous';
  @override
  Widget build(BuildContext context) {
    if (widget.api != null) {
      return RemoteCatalogPage(api: widget.api!, kitchenId: widget.kitchenId);
    }
    return PageFrame(
      title: 'Catalogue',
      subtitle:
          'Gérez les articles, catégories et personnalisations de vos menus.',
      actions: [
        FilledButton.icon(
          onPressed: () => _newProduct(context),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Nouvel article'),
        ),
      ],
      child: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final item in [
                  'Tous',
                  'Plats locaux',
                  'Burgers',
                  'Pizzas',
                  'Boissons',
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(item),
                      selected: category == item,
                      onSelected: (_) => setState(() => category = item),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Column(
              children: [
                for (final product in widget.store.products.where(
                  (p) => category == 'Tous' || p.category == category,
                ))
                  _productRow(context, product),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _productRow(BuildContext context, AdminProduct product) => Padding(
    padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
    child: Row(
      children: [
        Container(
          width: 50,
          height: 50,
          decoration: BoxDecoration(
            color: const Color(0xFFFFE9E3),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Icon(
            Icons.restaurant,
            color: product.available ? const Color(0xFFF45D3B) : Colors.grey,
          ),
        ),
        const SizedBox(width: 13),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                product.name,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                product.description,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Color(0xFF667085)),
              ),
              const SizedBox(height: 4),
              Text(
                product.category,
                style: const TextStyle(fontSize: 11, color: Color(0xFF98A2B3)),
              ),
            ],
          ),
        ),
        Text(
          '${product.price.toStringAsFixed(0)} F',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(width: 15),
        Switch(
          value: product.available,
          onChanged: (_) => widget.store.toggleProduct(product),
        ),
        IconButton(
          onPressed: () => _editProduct(context, product),
          icon: const Icon(Icons.edit_outlined),
        ),
      ],
    ),
  );

  void _newProduct(BuildContext context) => _productDialog(context);
  void _editProduct(BuildContext context, AdminProduct product) =>
      _productDialog(context, product: product);
  void _productDialog(BuildContext context, {AdminProduct? product}) {
    final name = TextEditingController(text: product?.name);
    final price = TextEditingController(
      text: product?.price.toStringAsFixed(0),
    );
    final description = TextEditingController(text: product?.description);
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(product == null ? 'Nouvel article' : 'Modifier l’article'),
        content: SizedBox(
          width: 450,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(
                  labelText: 'Nom de l’article',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: price,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Prix (F CFA)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: description,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Description'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () {
              final parsed = double.tryParse(price.text) ?? 0;
              if (name.text.trim().isEmpty || parsed <= 0) return;
              if (product == null) {
                widget.store.addProduct(
                  AdminProduct(
                    name: name.text.trim(),
                    category: 'Plats locaux',
                    price: parsed,
                    description: description.text.trim(),
                  ),
                );
              } else {
                widget.store.updateProduct(
                  product,
                  name: name.text.trim(),
                  price: parsed,
                  description: description.text.trim(),
                );
              }
              Navigator.pop(context);
              _snack(context, 'Article enregistré dans le catalogue');
            },
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );
  }
}

class RemoteCatalogPage extends StatefulWidget {
  const RemoteCatalogPage({required this.api, this.kitchenId, super.key});

  final AdminApiClient api;
  final String? kitchenId;

  @override
  State<RemoteCatalogPage> createState() => _RemoteCatalogPageState();
}

const Object _keep = Object();

class _MoveProductDialog extends StatefulWidget {
  const _MoveProductDialog({required this.product, required this.categories});
  final AdminProductRecord product;
  final List<AdminCategoryRecord> categories;
  @override
  State<_MoveProductDialog> createState() => _MoveProductDialogState();
}

class _MoveProductDialogState extends State<_MoveProductDialog> {
  final reason = TextEditingController();
  late String? target = widget.product.categoryId;

  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Déplacer ${widget.product.name}'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String?>(
          initialValue: target,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Catégorie'),
          items: [
            const DropdownMenuItem<String?>(
              value: null,
              child: Text('Sans catégorie'),
            ),
            for (final c in widget.categories)
              DropdownMenuItem<String?>(value: c.id, child: Text(c.name)),
          ],
          onChanged: (v) => setState(() => target = v),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: reason,
          decoration: const InputDecoration(labelText: 'Motif obligatoire'),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(
        onPressed: () {
          final text = reason.text.trim();
          if (text.length >= 3) Navigator.pop(context, (target, text));
        },
        child: const Text('Déplacer'),
      ),
    ],
  );
}

String _productStatusLabel(String status) => switch (status) {
  'ACTIVE' => 'Publié',
  'DRAFT' => 'Brouillon',
  'ARCHIVED' => 'Archivé',
  _ => status,
};

Color _stockStateColor(String? state) => switch (state) {
  'DISPONIBLE' => const Color(0xFF16865D),
  'FAIBLE' => const Color(0xFFB7791F),
  'RUPTURE' => const Color(0xFFD94A55),
  _ => const Color(0xFF667085),
};

String _stockAction(Object? action) => switch (action) {
  'catalog.stock.counted' => 'Comptage',
  'catalog.stock.adjusted' => 'Ajustement',
  'catalog.availability' => 'Disponibilité',
  _ => '$action',
};

String _stockChange(Map row) {
  final before = row['before'] is Map ? row['before'] as Map : const {};
  final after = row['after'] is Map ? row['after'] as Map : const {};
  if (after['stockQuantity'] != null) {
    return '${before['stockQuantity'] ?? '?'} → ${after['stockQuantity']}';
  }
  return '${before['available'] == true ? 'disponible' : 'indisponible'} → ${after['available'] == true ? 'disponible' : 'indisponible'}';
}

class _RemoteCatalogPageState extends State<RemoteCatalogPage> {
  late final AdminCatalogController controller;
  String category = '';

  @override
  void initState() {
    super.initState();
    controller = AdminCatalogController(widget.api, kitchenId: widget.kitchenId)
      ..load();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) {
      final categories = <String, String>{
        '': 'Tous',
        'uncategorized': 'Sans catégorie',
        for (final item in controller.categories) item.id: item.name,
      };
      final products = controller.items;
      return PageFrame(
        title: 'Catalogue',
        subtitle: controller.busy
            ? 'Chargement du catalogue…'
            : '${controller.total} articles Core API · données serveur',
        actions: [
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => CatalogPreparationPage(api: widget.api),
              ),
            ),
            icon: const Icon(Icons.fact_check_outlined, size: 18),
            label: const Text('Préparer la mise en vente'),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: controller.busy ? null : _categoriesDialog,
            icon: const Icon(Icons.category_outlined, size: 18),
            label: const Text('Catégories'),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: controller.busy ? null : controller.load,
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('Actualiser'),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            onPressed: widget.kitchenId == null || controller.busy
                ? null
                : () => _productDialog(),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Nouvel article'),
          ),
        ],
        child: Column(
          children: [
            if (widget.kitchenId == null)
              const PermissionState(
                title: 'Cuisine non sélectionnée',
                detail: 'La consultation reste disponible, mais la création nécessite une cuisine autorisée.',
              ),
            if (widget.kitchenId == null) const SizedBox(height: 14),
            TextField(
              onChanged: controller.searchChanged,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Rechercher par nom, référence ou SKU…',
              ),
            ),
            const SizedBox(height: 12),
            _catalogFilters(),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final item in categories.entries)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(item.value),
                        selected: category == item.key,
                        onSelected: (_) {
                          setState(() => category = item.key);
                          controller.filterChanged(item.key);
                        },
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (controller.busy && controller.items.isEmpty)
              const Padding(
                padding: EdgeInsets.all(40),
                child: CircularProgressIndicator(),
              )
            else if (controller.error != null && controller.items.isEmpty)
              ErrorState(
                title: 'Catalogue indisponible',
                detail: controller.error!,
                onRetry: controller.load,
              )
            else
              Card(
                child: products.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(32),
                        child: EmptyState(
                          icon: Icons.restaurant_menu_outlined,
                          message: 'Aucun article pour ces critères.',
                        ),
                      )
                    : Column(
                        children: [
                          for (final product in products)
                            _productRow(context, product),
                        ],
                      ),
              ),
            AdminPaginationBar(
              query: controller.query,
              shown: products.length,
              loading: controller.busy,
              error: controller.error,
              onPage: controller.goToPage,
            ),
            if (controller.error != null && controller.items.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  controller.error!,
                  style: const TextStyle(color: Color(0xFFD94A55)),
                ),
              ),
          ],
        ),
      );
    },
  );

  Widget _catalogFilter<T>(
    String label,
    T? value,
    Map<T?, String> options,
    ValueChanged<T?> onChanged,
  ) => SizedBox(
    width: MediaQuery.sizeOf(context).width < 480 ? 150 : 190,
    child: DropdownButtonFormField<T?>(
      key: ValueKey('filter-$label-$value'),
      initialValue: value,
      isExpanded: true,
      isDense: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final option in options.entries)
          DropdownMenuItem<T?>(value: option.key, child: Text(option.value)),
      ],
      onChanged: controller.busy ? null : onChanged,
    ),
  );

  Widget _catalogFilters() {
    final f = controller.filters;
    void apply({
      Object? status = _keep,
      Object? available = _keep,
      Object? stockState = _keep,
      Object? stockStale = _keep,
      Object? days = _keep,
      String? sort,
    }) => controller.filtersChanged(
      AdminProductFilters(
        status: identical(status, _keep) ? f.status : status as String?,
        available: identical(available, _keep)
            ? f.available
            : available as bool?,
        stockState: identical(stockState, _keep)
            ? f.stockState
            : stockState as String?,
        stockStale: identical(stockStale, _keep)
            ? f.stockStale
            : stockStale as bool?,
        updatedWithinDays: identical(days, _keep)
            ? f.updatedWithinDays
            : days as int?,
        sort: sort ?? f.sort,
      ),
    );
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _catalogFilter<String>('Statut', f.status, const {
            null: 'Tous',
            'ACTIVE': 'Publié',
            'DRAFT': 'Brouillon',
            'ARCHIVED': 'Archivé',
          }, (v) => apply(status: v)),
          _catalogFilter<bool>('Disponibilité', f.available, const {
            null: 'Toutes',
            true: 'Disponible',
            false: 'Indisponible',
          }, (v) => apply(available: v)),
          _catalogFilter<String>('Stock', f.stockState, const {
            null: 'Tous',
            'DISPONIBLE': 'Disponible',
            'FAIBLE': 'Stock faible',
            'RUPTURE': 'Rupture',
            'INDISPONIBLE': 'Indisponible',
            'INCONNU': 'Inconnu',
          }, (v) => apply(stockState: v)),
          _catalogFilter<bool>('Comptage', f.stockStale, const {
            null: 'Tous',
            true: 'Obsolète',
          }, (v) => apply(stockStale: v)),
          _catalogFilter<int>('Modifié', f.updatedWithinDays, const {
            null: 'Toute date',
            1: 'Dernières 24 h',
            7: '7 derniers jours',
            30: '30 derniers jours',
          }, (v) => apply(days: v)),
          _catalogFilter<String>('Tri', f.sort, const {
            'created': 'Création récente',
            'updated': 'Modification récente',
            'name': 'Nom',
          }, (v) => apply(sort: v ?? 'created')),
          if (f.active)
            TextButton(
              onPressed: controller.busy
                  ? null
                  : () =>
                        controller.filtersChanged(const AdminProductFilters()),
              child: const Text('Effacer les filtres'),
            ),
        ],
      ),
    );
  }

  Future<void> _stockHistory(AdminProductRecord product) async {
    // Le journal complet couvre aussi les commandes ; l'audit reste le repli sans droit d'inventaire.
    if (widget.api.allows('inventory.read')) {
      return showProductStockHistory(context, widget.api, product.id);
    }
    Object? data;
    String? failure;
    try {
      data = await widget.api.get(
        '/admin/catalog/products/${product.id}/stock-history?limit=50',
        authenticated: true,
      );
    } on AdminApiException catch (e) {
      failure = e.message;
    }
    if (!mounted) return;
    final rows = data is Map && data['items'] is List
        ? (data['items'] as List).whereType<Map>().toList()
        : const <Map>[];
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Historique du stock · ${product.name}'),
        content: SizedBox(
          width: 520,
          child: failure != null
              ? Text(failure)
              : rows.isEmpty
              ? const Text('Aucun comptage ni ajustement enregistré.')
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final row in rows)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${_stockAction(row['action'])} : ${_stockChange(row)}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '${row['actorName'] ?? 'Inconnu'} · ${row['reason'] ?? ''}\n${_dashboardDate(DateTime.parse('${row['createdAt']}'))}',
                        ),
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Fermer'),
          ),
        ],
      ),
    );
  }

  Future<void> _moveProduct(AdminProductRecord product) async {
    final choice = await showDialog<(String?, String)>(
      context: context,
      builder: (_) => _MoveProductDialog(
        product: product,
        categories: controller.categories,
      ),
    );
    if (choice == null) return;
    final ok = await controller.moveProducts(
      [product.id],
      choice.$1,
      choice.$2,
    );
    if (mounted) {
      _snack(
        context,
        ok ? 'Article déplacé.' : controller.error ?? 'Déplacement impossible.',
      );
    }
  }

  Future<void> _moveCategory(AdminCategoryRecord category, int delta) async {
    final ids = controller.categories.map((c) => c.id).toList();
    final index = ids.indexOf(category.id);
    final next = index + delta;
    if (index < 0 || next < 0 || next >= ids.length) return;
    ids[index] = ids[next];
    ids[next] = category.id;
    final ok = await controller.reorderCategories(
      ids,
      'Réorganisation de l’ordre des catégories',
    );
    if (mounted && !ok) {
      _snack(context, controller.error ?? 'Ordre non enregistré.');
    }
  }

  Widget _productRow(
    BuildContext context,
    AdminProductRecord product,
  ) => Padding(
    padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
    child: Row(
      children: [
        Container(
          width: 50,
          height: 50,
          decoration: BoxDecoration(
            color: const Color(0xFFFFE9E3),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Icon(
            Icons.restaurant,
            color: product.available
                ? const Color(0xFFF45D3B)
                : const Color(0xFF98A2B3),
          ),
        ),
        const SizedBox(width: 13),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                product.name,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                product.description.isEmpty
                    ? 'Aucune description'
                    : product.description,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Color(0xFF667085)),
              ),
              const SizedBox(height: 4),
              Text(
                '${product.categoryName} · ${_productStatusLabel(product.status)}${product.slug.isEmpty ? '' : ' · ${product.slug}'}',
                style: const TextStyle(fontSize: 11, color: Color(0xFF667085)),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  LabelPill(
                    label: stockStateLabel(product.stockState),
                    color: _stockStateColor(product.stockState),
                  ),
                  if (product.stockStale)
                    const LabelPill(
                      label: 'Comptage obsolète',
                      color: Color(0xFFB7791F),
                    ),
                ],
              ),
            ],
          ),
        ),
        Text(
          formatXof(product.basePriceMinor),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(width: 12),
        PopupMenuButton<String>(
          tooltip: 'Actions de l’article',
          onSelected: (action) {
            if (action == 'advanced') _advanced(product);
            if (action == 'edit') _productDialog(product: product);
            if (action == 'availability') {
              _setAvailability(product, !product.available);
            }
            if (action == 'archive') _archive(product);
            if (action == 'stockHistory') _stockHistory(product);
            if (action == 'move') _moveProduct(product);
          },
          itemBuilder: (_) => [
            const PopupMenuItem(
              value: 'advanced',
              child: Text('Réglages, publication et historique'),
            ),
            const PopupMenuItem(
              value: 'stockHistory',
              child: Text('Historique du stock'),
            ),
            if (product.status != 'ARCHIVED' &&
                !controller.busy &&
                widget.api.allows('catalog.write'))
              const PopupMenuItem(
                value: 'move',
                child: Text('Déplacer vers une catégorie'),
              ),
            if (product.status != 'ARCHIVED' &&
                !controller.busy &&
                widget.api.kitchenScope.canMutate &&
                widget.api.allows('catalog.write')) ...[
              const PopupMenuItem(
                value: 'edit',
                child: Text('Modifier l’article'),
              ),
              PopupMenuItem(
                value: 'availability',
                child: Text(
                  product.available
                      ? 'Rendre indisponible'
                      : 'Rendre disponible',
                ),
              ),
              if (product.status != 'ARCHIVED')
                const PopupMenuItem(value: 'archive', child: Text('Archiver')),
            ],
          ],
        ),
      ],
    ),
  );

  Future<void> _advanced(AdminProductRecord product) async {
    final revision = widget.api.kitchenScope.revision;
    final session = widget.api.sessionVersion.value;
    try {
      final data = await widget.api.get(
        '/admin/catalog/products/${product.id}',
        authenticated: true,
      );
      if (!mounted ||
          revision != widget.api.kitchenScope.revision ||
          session != widget.api.sessionVersion.value) {
        return;
      }
      if (data is! Map<String, dynamic>) throw const FormatException();
      await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => CatalogAdvancedDialog(api: widget.api, product: data),
      );
      if (mounted) await controller.load();
    } catch (e) {
      if (mounted) {
        _snack(
          context,
          e is AdminApiException ? e.message : 'Article indisponible.',
        );
      }
    }
  }

  Future<void> _setAvailability(
    AdminProductRecord product,
    bool available,
  ) async {
    final ok = await controller.setAvailability(product.id, available);
    if (mounted && !ok) {
      _snack(context, controller.error ?? 'Disponibilité non modifiée');
    }
  }

  Future<void> _archive(AdminProductRecord product) async {
    final reason = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Archiver ${product.name} ?'),
        content: TextField(
          controller: reason,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(labelText: 'Motif obligatoire'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => reason.text.trim().length < 3
                ? null
                : Navigator.pop(dialogContext, true),
            child: const Text('Archiver'),
          ),
        ],
      ),
    );
    final reasonValue = reason.text.trim();
    reason.dispose();
    if (confirmed != true) return;
    final ok = await controller.archive(product.id, reasonValue);
    if (mounted && !ok) {
      _snack(context, controller.error ?? 'Article non archivé');
    }
  }

  Future<void> _categoriesDialog() => showDialog<void>(
    context: context,
    builder: (dialogContext) => AnimatedBuilder(
      animation: controller,
      builder: (context, _) => AlertDialog(
        title: const Text('Catégories Core API'),
        content: SizedBox(
          width: 460,
          child: controller.categories.isEmpty
              ? const EmptyState(
                  icon: Icons.category_outlined,
                  message: 'Aucune catégorie disponible.',
                )
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final category in controller.categories)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          category.name,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '${category.slug} · ordre ${category.sortOrder} · ${category.productCount} article(s)${category.imageUrl == null ? ' · sans image' : ''}',
                        ),
                        leading: category.imageUrl == null
                            ? const Icon(Icons.image_not_supported_outlined)
                            : ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Image.network(
                                  category.imageUrl!,
                                  width: 40,
                                  height: 40,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) =>
                                      const Icon(Icons.broken_image_outlined),
                                ),
                              ),
                        trailing: Wrap(
                          children: [
                            IconButton(
                              tooltip: 'Monter',
                              onPressed:
                                  widget.api.kitchenScope.canMutate &&
                                      !controller.busy &&
                                      controller.categories.first.id !=
                                          category.id
                                  ? () => _moveCategory(category, -1)
                                  : null,
                              icon: const Icon(Icons.arrow_upward),
                            ),
                            IconButton(
                              tooltip: 'Descendre',
                              onPressed:
                                  widget.api.kitchenScope.canMutate &&
                                      !controller.busy &&
                                      controller.categories.last.id !=
                                          category.id
                                  ? () => _moveCategory(category, 1)
                                  : null,
                              icon: const Icon(Icons.arrow_downward),
                            ),
                            IconButton(
                              tooltip: 'Modifier',
                              onPressed: widget.api.kitchenScope.canMutate
                                  ? () => _categoryDialog(category)
                                  : null,
                              icon: const Icon(Icons.edit_outlined),
                            ),
                            IconButton(
                              tooltip: category.productCount > 0
                                  ? 'Catégorie utilisée : déplacez d’abord ses articles'
                                  : 'Supprimer',
                              onPressed:
                                  widget.api.kitchenScope.canMutate &&
                                      category.productCount == 0
                                  ? () => _deleteCategory(category)
                                  : null,
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Fermer'),
          ),
          FilledButton.icon(
            onPressed: widget.api.kitchenScope.canMutate
                ? () => _categoryDialog()
                : null,
            icon: const Icon(Icons.add, size: 17),
            label: const Text('Nouvelle catégorie'),
          ),
        ],
      ),
    ),
  );

  Future<void> _categoryDialog([AdminCategoryRecord? category]) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CatalogEditorDialog(
        api: widget.api,
        kind: CatalogEditorKind.category,
        kitchenId: widget.kitchenId,
        category: category,
      ),
    );
    if (!mounted || !controller.isCurrentContext) return;
    await controller.load();
    if (mounted && saved == true) {
      _snack(context, 'Catégorie enregistrée dans le Core API');
    }
  }

  Future<void> _deleteCategory(AdminCategoryRecord category) async {
    final reason = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Supprimer ${category.name} ?'),
        content: TextField(
          controller: reason,
          minLines: 2,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Motif obligatoire'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => reason.text.trim().length < 3
                ? null
                : Navigator.pop(dialogContext, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    final reasonValue = reason.text.trim();
    reason.dispose();
    if (confirmed != true) return;
    final ok = await controller.deleteCategory(category.id, reasonValue);
    if (mounted && !ok) {
      _snack(context, controller.error ?? 'Catégorie non supprimée');
    }
  }

  Future<void> _productDialog({AdminProductRecord? product}) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CatalogEditorDialog(
        api: widget.api,
        kind: CatalogEditorKind.product,
        kitchenId: widget.kitchenId,
        product: product,
        categories: controller.categories,
      ),
    );
    if (!mounted || !controller.isCurrentContext) return;
    await controller.load();
    if (mounted && saved == true) {
      _snack(context, 'Article enregistré dans le Core API');
    }
  }
}

class FoodBuilderPage extends StatefulWidget {
  const FoodBuilderPage({required this.store, super.key});
  final AdminStore store;

  @override
  State<FoodBuilderPage> createState() => _FoodBuilderPageState();
}

class _FoodBuilderPageState extends State<FoodBuilderPage> {
  int selectedGroup = 0;

  @override
  Widget build(BuildContext context) {
    final groups = widget.store.optionGroups;
    if (groups.isEmpty) {
      return PageFrame(
        title: 'Food Builder administratif',
        subtitle: 'Configurez les règles de personnalisation côté client.',
        actions: [
          FilledButton.icon(
            onPressed: _newGroup,
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Nouveau groupe'),
          ),
        ],
        child: const EmptyState(
          icon: Icons.tune_outlined,
          message: 'Aucun groupe d’options configuré',
        ),
      );
    }
    selectedGroup = selectedGroup.clamp(0, groups.length - 1);
    final group = groups[selectedGroup];
    return PageFrame(
      title: 'Food Builder administratif',
      subtitle: 'Préparez les groupes, contraintes et suppléments consommés par le configurateur client.',
      actions: [
        OutlinedButton.icon(
          onPressed: () => _snack(context, 'Aperçu client simulé ouvert'),
          icon: const Icon(Icons.visibility_outlined, size: 18),
          label: const Text('Aperçu client'),
        ),
        FilledButton.icon(
          onPressed: _newGroup,
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Nouveau groupe'),
        ),
      ],
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 850;
          final groupsPanel = _groupsPanel(groups);
          final detailPanel = _groupDetail(group);
          return narrow
              ? Column(
                  children: [
                    groupsPanel,
                    const SizedBox(height: 16),
                    detailPanel,
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: 270, child: groupsPanel),
                    const SizedBox(width: 16),
                    Expanded(child: detailPanel),
                  ],
                );
        },
      ),
    );
  }

  Widget _groupsPanel(List<AdminOptionGroup> groups) => Card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(18, 18, 18, 10),
          child: Text(
            'Groupes d’options',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
          ),
        ),
        for (var index = 0; index < groups.length; index++)
          ListTile(
            selected: selectedGroup == index,
            selectedTileColor: const Color(0xFFFFE9E3),
            leading: Icon(
              Icons.drag_indicator,
              color: selectedGroup == index
                  ? const Color(0xFFF45D3B)
                  : const Color(0xFF98A2B3),
            ),
            title: Text(
              groups[index].name,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              '${groups[index].options.length} choix · ${groups[index].required ? 'obligatoire' : 'facultatif'}',
            ),
            trailing: Icon(
              groups[index].available
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
            ),
            onTap: () => setState(() => selectedGroup = index),
          ),
      ],
    ),
  );

  Widget _groupDetail(AdminOptionGroup group) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      group.name,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Règles appliquées lors de la composition du repas',
                      style: TextStyle(color: Color(0xFF667085), fontSize: 12),
                    ),
                  ],
                ),
              ),
              Switch(
                value: group.available,
                onChanged: (_) {
                  widget.store.toggleOptionGroup(group);
                  setState(() {});
                },
              ),
            ],
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              SizedBox(
                width: 150,
                child: DropdownButtonFormField<int>(
                  isExpanded: true,
                  initialValue: group.minimum,
                  decoration: const InputDecoration(labelText: 'Minimum'),
                  items: [
                    for (var value = 0; value <= 3; value++)
                      DropdownMenuItem(
                        value: value,
                        child: Text('$value choix'),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null && value <= group.maximum) {
                      setState(() => group.minimum = value);
                    }
                  },
                ),
              ),
              SizedBox(
                width: 150,
                child: DropdownButtonFormField<int>(
                  isExpanded: true,
                  initialValue: group.maximum,
                  decoration: const InputDecoration(labelText: 'Maximum'),
                  items: [
                    for (var value = 1; value <= 4; value++)
                      DropdownMenuItem(
                        value: value,
                        child: Text('$value choix'),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null && value >= group.minimum) {
                      setState(() => group.maximum = value);
                    }
                  },
                ),
              ),
              LabelPill(
                label: group.required
                    ? 'Choix obligatoire'
                    : 'Choix facultatif',
                color: group.required
                    ? const Color(0xFF6D5CE7)
                    : const Color(0xFF667085),
              ),
            ],
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Choix disponibles',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => _newChoice(group),
                icon: const Icon(Icons.add, size: 17),
                label: const Text('Ajouter un choix'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final option in group.options)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Switch(
                    value: option.available,
                    onChanged: (_) {
                      widget.store.toggleOption(option);
                      setState(() {});
                    },
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          option.name,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        if (option.incompatibleWith.isNotEmpty)
                          Text(
                            'Incompatible avec ${option.incompatibleWith}',
                            style: const TextStyle(
                              color: Color(0xFFD94A55),
                              fontSize: 11,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Text(
                    option.price == 0 ? 'Inclus' : '+ ${option.price} F',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  IconButton(
                    tooltip: 'Modifier le prix',
                    onPressed: () => _editChoicePrice(option),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );

  void _newGroup() {
    final controller = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Nouveau groupe d’options'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Nom du groupe'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () {
              final name = controller.text.trim();
              if (name.isEmpty) return;
              final group = AdminOptionGroup(
                name: name,
                required: false,
                minimum: 0,
                maximum: 1,
                options: [],
              );
              widget.store.addOptionGroup(group);
              setState(
                () => selectedGroup = widget.store.optionGroups.length - 1,
              );
              Navigator.pop(dialogContext);
            },
            child: const Text('Créer'),
          ),
        ],
      ),
    );
  }

  void _newChoice(AdminOptionGroup group) {
    final name = TextEditingController();
    final price = TextEditingController(text: '0');
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Ajouter dans ${group.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'Nom du choix'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: price,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Supplément en F'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () {
              final optionName = name.text.trim();
              final optionPrice = int.tryParse(price.text) ?? 0;
              if (optionName.isEmpty || optionPrice < 0) return;
              widget.store.addOption(
                group,
                AdminOptionChoice(name: optionName, price: optionPrice),
              );
              setState(() {});
              Navigator.pop(dialogContext);
            },
            child: const Text('Ajouter'),
          ),
        ],
      ),
    );
  }

  void _editChoicePrice(AdminOptionChoice option) {
    final price = TextEditingController(text: '${option.price}');
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Modifier ${option.name}'),
        content: TextField(
          controller: price,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Supplément en F'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () {
              final value = int.tryParse(price.text);
              if (value == null || value < 0) return;
              option.price = value;
              setState(() {});
              Navigator.pop(dialogContext);
            },
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );
  }
}

class InventoryPage extends StatelessWidget {
  const InventoryPage({
    required this.store,
    this.api,
    this.kitchenId,
    super.key,
  });
  final AdminStore store;
  final AdminApiClient? api;
  final String? kitchenId;

  @override
  Widget build(BuildContext context) {
    if (api != null) {
      return RemoteInventoryPage(api: api!, kitchenId: kitchenId);
    }
    return PageFrame(
      title: 'Stocks & recettes',
      subtitle: 'Suivez les niveaux, les seuils et les besoins de réapprovisionnement.',
      actions: [
        OutlinedButton.icon(
          onPressed: () => _snack(context, 'Bon de réception simulé créé'),
          icon: const Icon(Icons.add_business_outlined, size: 18),
          label: const Text('Réceptionner'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              SizedBox(
                width: 210,
                child: StatCard(
                  label: 'Articles suivis',
                  value: '${store.ingredients.length}',
                  icon: Icons.inventory_2_outlined,
                  color: const Color(0xFF6D5CE7),
                ),
              ),
              SizedBox(
                width: 210,
                child: StatCard(
                  label: 'Stock faible',
                  value: '${store.lowStock}',
                  icon: Icons.warning_amber_outlined,
                  color: const Color(0xFFF59E0B),
                ),
              ),
              SizedBox(
                width: 210,
                child: StatCard(
                  label: 'Recettes actives',
                  value:
                      '${store.recipes.where((recipe) => recipe.active).length}',
                  icon: Icons.menu_book_outlined,
                  color: const Color(0xFF16865D),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                children: [
                  const Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Niveaux de stock',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      Text(
                        'Dernière synchronisation : maintenant',
                        style: TextStyle(
                          fontSize: 11,
                          color: Color(0xFF98A2B3),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  for (final ingredient in store.ingredients)
                    _ingredientRow(context, ingredient),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Recettes de production',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      Text(
                        '${store.recipes.length} recettes actives',
                        style: const TextStyle(
                          color: Color(0xFF667085),
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  for (final recipe in store.recipes)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFFE8F7EF),
                        child: Icon(
                          Icons.menu_book_outlined,
                          color: Color(0xFF16865D),
                        ),
                      ),
                      title: Text(
                        recipe.name,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${recipe.product} · ${recipe.preparationTime} min · coût ${recipe.cost} F',
                      ),
                      trailing: FilledButton.tonal(
                        onPressed: () {
                          store.simulateRecipePreparation(recipe);
                          _snack(
                            context,
                            'Préparation simulée : ${recipe.product}',
                          );
                        },
                        child: const Text('Préparer en démo'),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Derniers mouvements',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                  const SizedBox(height: 8),
                  for (final movement in store.stockMovements.take(5))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        movement.type == 'Sortie'
                            ? Icons.arrow_upward_rounded
                            : Icons.arrow_downward_rounded,
                        color: movement.type == 'Sortie'
                            ? const Color(0xFFEAA238)
                            : const Color(0xFF16865D),
                      ),
                      title: Text(
                        movement.ingredient,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text('${movement.reason} · ${movement.time}'),
                      trailing: Text(
                        '${movement.type == 'Sortie' ? '-' : '+'}${movement.quantity} ${movement.unit}',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _ingredientRow(BuildContext context, AdminIngredient ingredient) {
    final low = ingredient.quantity < ingredient.minimum;
    final ratio = (ingredient.quantity / (ingredient.minimum * 2)).clamp(
      0.0,
      1.0,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 13),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: (low ? const Color(0xFFF59E0B) : const Color(0xFF16865D))
                  .withValues(alpha: .11),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              Icons.grain,
              color: low ? const Color(0xFFF59E0B) : const Color(0xFF16865D),
              size: 19,
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 145,
            child: Text(
              ingredient.name,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 9,
                color: low ? const Color(0xFFF59E0B) : const Color(0xFF16865D),
                backgroundColor: const Color(0xFFEFF1F4),
              ),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 80,
            child: Text(
              '${ingredient.quantity.toStringAsFixed(ingredient.quantity % 1 == 0 ? 0 : 1)} ${ingredient.unit}',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: low ? const Color(0xFFD97706) : const Color(0xFF344054),
              ),
            ),
          ),
          OutlinedButton(
            onPressed: () {
              store.simulateStockout(ingredient);
              _snack(
                context,
                low
                    ? '${ingredient.name} réapprovisionné en démo'
                    : '${ingredient.name} marqué en rupture',
              );
            },
            child: Text(low ? 'Réapprovisionner' : 'Simuler rupture'),
          ),
        ],
      ),
    );
  }
}

class RemoteInventoryPage extends StatefulWidget {
  const RemoteInventoryPage({required this.api, this.kitchenId, super.key});

  final AdminApiClient api;
  final String? kitchenId;

  @override
  State<RemoteInventoryPage> createState() => _RemoteInventoryPageState();
}

class _RemoteInventoryPageState extends State<RemoteInventoryPage> {
  late final AdminInventoryController controller;

  @override
  void initState() {
    super.initState();
    controller = AdminInventoryController(
      widget.api,
      kitchenId: widget.kitchenId,
    )..load();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) {
      final ingredients = controller.items;
      final lowStock = controller.items.where((item) => item.lowStock).length;
      return PageFrame(
        title: 'Stocks & recettes',
        subtitle:
            '${controller.total} ingrédients Core API · mouvements serveur',
        actions: [
          OutlinedButton.icon(
            onPressed: controller.busy ? null : controller.refresh,
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('Actualiser'),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            onPressed:
                widget.kitchenId == null ||
                    controller.busy ||
                    !widget.api.allows('inventory.write')
                ? null
                : () => _ingredientDialog(),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Nouvel ingrédient'),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed:
                widget.kitchenId == null ||
                    controller.busy ||
                    (!widget.api.kitchenScope.canMutate ||
                        !widget.api.allows('inventory.write'))
                ? null
                : () => _recipeDialog(),
            icon: const Icon(Icons.menu_book_outlined, size: 18),
            label: const Text('Nouvelle recette'),
          ),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.kitchenId == null)
              const PermissionState(
                title: 'Cuisine non sélectionnée',
                detail: 'La consultation reste disponible, mais les mutations nécessitent une cuisine autorisée.',
              ),
            if (widget.kitchenId == null) const SizedBox(height: 14),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                StatCard(
                  label: 'Articles suivis',
                  value: '${controller.total}',
                  icon: Icons.inventory_2_outlined,
                  color: const Color(0xFF6D5CE7),
                ),
                StatCard(
                  label: 'Stock faible (page)',
                  value: '$lowStock',
                  icon: Icons.warning_amber_outlined,
                  color: const Color(0xFFEAA238),
                ),
                StatCard(
                  label: 'Mouvements (30 jours)',
                  value: '${controller.movementsQuery.total}',
                  icon: Icons.swap_vert_outlined,
                  color: const Color(0xFF16865D),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              onChanged: (value) =>
                  controller.searchChanged(controller.query, value),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Rechercher un ingrédient…',
              ),
            ),
            const SizedBox(height: 16),
            if (controller.busy && controller.items.isEmpty)
              const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (controller.error != null && controller.items.isEmpty)
              ErrorState(
                title: 'Stocks indisponibles',
                detail: controller.error!,
                onRetry: controller.load,
              )
            else
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    children: [
                      const Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Niveaux de stock réels',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                              ),
                            ),
                          ),
                          Flexible(
                            child: Text(
                              'Quantité disponible = stock - réservé',
                              style: TextStyle(
                                fontSize: 11,
                                color: Color(0xFF667085),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (ingredients.isEmpty)
                        const EmptyState(
                          icon: Icons.inventory_2_outlined,
                          message: 'Aucun ingrédient trouvé.',
                        ),
                      for (final ingredient in ingredients)
                        _ingredientRow(context, ingredient),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 18),
            AdminPaginationBar(
              query: controller.query,
              shown: ingredients.length,
              loading: controller.busy,
              error: controller.error,
              onPage: (page) => controller.goToPage(controller.query, page),
            ),
            _movementsCard(),
            const SizedBox(height: 18),
            _recipesCard(),
            if (controller.error != null && controller.items.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  controller.error!,
                  style: const TextStyle(color: Color(0xFFD94A55)),
                ),
              ),
          ],
        ),
      );
    },
  );

  Widget _recipesCard() {
    final productNames = {
      for (final product in controller.products) product.id: product.name,
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Recettes et brouillons',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                ),
                Text(
                  '${controller.recipesQuery.total} recettes',
                  style: const TextStyle(
                    color: Color(0xFF667085),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              onChanged: (value) =>
                  controller.searchChanged(controller.recipesQuery, value),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Rechercher une recette par nom…',
              ),
            ),
            AdminPaginationBar(
              query: controller.recipesQuery,
              shown: controller.recipes.length,
              loading: controller.busy,
              error: controller.error,
              onPage: (page) =>
                  controller.goToPage(controller.recipesQuery, page),
            ),
            if (controller.recipes.isEmpty)
              const EmptyState(
                icon: Icons.menu_book_outlined,
                message: 'Aucune recette enregistrée dans le Core API.',
              ),
            for (final recipe in controller.recipes)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFE8F7EF),
                  child: Icon(
                    Icons.menu_book_outlined,
                    color: Color(0xFF16865D),
                  ),
                ),
                title: Text(
                  recipe.name,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${recipe.status == 'DRAFT' ? 'Brouillon' : 'Active en production'} · ${productNames[recipe.productId] ?? recipe.productId} · ${recipe.ingredients.length} ingrédients · v${recipe.version}',
                ),
                trailing: Wrap(
                  children: [
                    IconButton(
                      tooltip: 'Modifier',
                      onPressed:
                          controller.busy ||
                              (!widget.api.kitchenScope.canMutate ||
                                  !widget.api.allows('inventory.write'))
                          ? null
                          : () => _recipeDialog(recipe: recipe),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                    IconButton(
                      tooltip: 'Supprimer',
                      onPressed:
                          controller.busy ||
                              (!widget.api.kitchenScope.canMutate ||
                                  !widget.api.allows('inventory.write'))
                          ? null
                          : () => _deleteRecipe(recipe),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _ingredientRow(
    BuildContext context,
    AdminIngredientRecord ingredient,
  ) {
    final canWrite =
        !controller.busy &&
        widget.api.kitchenScope.canMutate &&
        widget.api.allows('inventory.write');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            ingredient.name,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            'Physique : ${ingredient.quantity} ${ingredient.unit} · réservé : ${ingredient.reserved} ${ingredient.unit}',
          ),
          Text(
            'Disponible : ${ingredient.availableQuantity} ${ingredient.unit} · seuil : ${ingredient.threshold} ${ingredient.unit}',
            style: TextStyle(
              color: ingredient.lowStock
                  ? const Color(0xFF985B05)
                  : const Color(0xFF16865D),
              fontWeight: FontWeight.w600,
            ),
          ),
          Wrap(
            spacing: 8,
            children: [
              TextButton.icon(
                onPressed: canWrite ? () => _adjustDialog(ingredient) : null,
                icon: const Icon(Icons.tune_outlined),
                label: const Text('Comptage / perte / ajustement'),
              ),
              TextButton.icon(
                onPressed: canWrite
                    ? () => _ingredientDialog(ingredient: ingredient)
                    : null,
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Modifier la fiche'),
              ),
            ],
          ),
          const Divider(height: 1),
        ],
      ),
    );
  }

  Widget _movementsCard() {
    final names = {for (final item in controller.items) item.id: item.name};
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Derniers mouvements réels',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
            const SizedBox(height: 8),
            TextField(
              onChanged: (value) =>
                  controller.searchChanged(controller.movementsQuery, value),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Ingrédient, motif ou référence du mouvement…',
              ),
            ),
            AdminPaginationBar(
              query: controller.movementsQuery,
              shown: controller.movements.length,
              loading: controller.busy,
              error: controller.error,
              onPage: (page) =>
                  controller.goToPage(controller.movementsQuery, page),
            ),
            if (controller.movements.isEmpty)
              const EmptyState(
                icon: Icons.swap_vert_outlined,
                message: 'Aucun mouvement sur la période.',
              ),
            for (final movement in controller.movements)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  movement.quantity < 0
                      ? Icons.arrow_upward_rounded
                      : Icons.arrow_downward_rounded,
                  color: movement.quantity < 0
                      ? const Color(0xFFEAA238)
                      : const Color(0xFF16865D),
                ),
                title: Text(
                  names[movement.ingredientId] ?? movement.ingredientId,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${movementKind(movement.kind)} · ${movement.reason} · ${movement.createdAt?.toLocal().toString().substring(0, 16) ?? '—'}',
                ),
                trailing: Text(
                  '${movement.quantity > 0 ? '+' : ''}${movement.quantity}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _adjustDialog(AdminIngredientRecord ingredient) async {
    await changeIngredientStock(context, widget.api, ingredient);
    if (mounted && controller.isCurrentContext) await controller.load();
  }

  Future<void> _ingredientDialog({AdminIngredientRecord? ingredient}) async {
    if (widget.kitchenId == null || !widget.api.allows('inventory.write')) {
      return;
    }
    await editIngredient(context, widget.api, widget.kitchenId!, ingredient);
    if (mounted && controller.isCurrentContext) await controller.load();
  }

  Future<void> _recipeDialog({AdminRecipeRecord? recipe}) async {
    final loaded = await controller.loadRecipeChoices();
    if (!mounted || !controller.isCurrentContext) return;
    if (!loaded) {
      _snack(context, controller.error ?? 'Choix de recette indisponibles.');
      return;
    }
    if (controller.products.isEmpty || controller.recipeIngredients.isEmpty) {
      _snack(context, 'Crée un produit et un ingrédient avant la recette.');
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CatalogEditorDialog(
        api: widget.api,
        kind: CatalogEditorKind.recipe,
        kitchenId: widget.kitchenId,
        recipe: recipe,
        products: controller.products,
        ingredients: controller.recipeIngredients,
      ),
    );
    if (!mounted || !controller.isCurrentContext) return;
    await controller.load();
    if (mounted && saved == true) {
      _snack(context, 'Recette enregistrée dans le Core API');
    }
  }

  Future<void> _deleteRecipe(AdminRecipeRecord recipe) async {
    final reason = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Supprimer ${recipe.name} ?'),
        content: TextField(
          controller: reason,
          minLines: 2,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Motif obligatoire'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () {
              if (reason.text.trim().length < 3) return;
              Navigator.pop(dialogContext, true);
            },
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    final reasonValue = reason.text.trim();
    reason.dispose();
    if (confirmed != true) return;
    final ok = await controller.deleteRecipe(recipe.id, reasonValue);
    if (mounted) {
      _snack(
        context,
        ok
            ? 'Recette supprimée du Core API'
            : controller.error ?? 'Suppression refusée',
      );
    }
  }
}

class NetworkPage extends StatelessWidget {
  const NetworkPage({required this.store, super.key});
  final AdminStore store;
  @override
  Widget build(BuildContext context) => PageFrame(
    title: 'Cuisines & réseau',
    subtitle: 'Pilotez vos établissements, zones de livraison et horaires.',
    actions: [
      FilledButton.icon(
        onPressed: () =>
            _snack(context, 'Formulaire de nouvelle cuisine ouvert en démo'),
        icon: const Icon(Icons.add, size: 18),
        label: const Text('Nouvelle cuisine'),
      ),
    ],
    child: Column(
      children: [
        for (final kitchen in store.kitchens)
          Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFE9E3),
                      borderRadius: BorderRadius.circular(15),
                    ),
                    child: const Icon(
                      Icons.storefront_outlined,
                      color: Color(0xFFF45D3B),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          kitchen.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          kitchen.city,
                          style: const TextStyle(
                            color: Color(0xFF667085),
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Text(
                              '${kitchen.orders} commandes',
                              style: const TextStyle(fontSize: 12),
                            ),
                            const SizedBox(width: 12),
                            Text(
                              '${kitchen.revenue.toStringAsFixed(0)} F',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: (kitchen.open
                          ? const Color(0xFFE8F7EF)
                          : const Color(0xFFF2F4F7)),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Text(
                      kitchen.open ? 'Ouverte' : 'Fermée',
                      style: TextStyle(
                        color: kitchen.open
                            ? const Color(0xFF16865D)
                            : const Color(0xFF667085),
                        fontWeight: FontWeight.bold,
                        fontSize: 11,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Switch(
                    value: kitchen.open,
                    onChanged: (_) => store.toggleKitchen(kitchen),
                  ),
                  IconButton(
                    onPressed: () =>
                        _snack(context, 'Détails de ${kitchen.name}'),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}

class DispatchPage extends StatelessWidget {
  const DispatchPage({required this.store, super.key});
  final AdminStore store;

  @override
  Widget build(BuildContext context) {
    final toAssign = store.orders.where(
      (order) => order.status == OrderStatus.ready && order.driver == null,
    );
    final active = store.orders.where(
      (order) =>
          order.status == OrderStatus.delivering ||
          (order.status == OrderStatus.ready && order.driver != null),
    );
    return PageFrame(
      title: 'Dispatch & livreurs',
      subtitle: 'Affectez les courses aux livreurs éligibles et suivez les missions en cours.',
      actions: [
        OutlinedButton.icon(
          onPressed: () => _snack(context, 'Carte temps réel ouverte en démo'),
          icon: const Icon(Icons.map_outlined, size: 18),
          label: const Text('Carte temps réel'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Missions à attribuer',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      LabelPill(
                        label: '${toAssign.length} en attente',
                        color: toAssign.isEmpty
                            ? const Color(0xFF16865D)
                            : const Color(0xFFEAA238),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (toAssign.isEmpty)
                    const EmptyState(
                      icon: Icons.check_circle_outline,
                      message: 'Aucune course à attribuer. Les commandes prêtes sont déjà prises en charge.',
                    ),
                  for (final order in toAssign)
                    _missionTile(context, order, pending: true),
                  const SizedBox(height: 18),
                  const Text(
                    'Courses actives',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                  const SizedBox(height: 12),
                  if (active.isEmpty)
                    const EmptyState(
                      icon: Icons.route_outlined,
                      message: 'Aucune course active. Les nouvelles missions apparaîtront ici.',
                    ),
                  for (final order in active) _missionTile(context, order),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            'Flotte disponible',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          Card(
            child: Column(
              children: [
                for (final driver in store.drivers)
                  ListTile(
                    leading: CircleAvatar(
                      backgroundColor: const Color(0xFFFFE9E3),
                      child: Text(
                        driver.initials,
                        style: const TextStyle(
                          color: Color(0xFFF45D3B),
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    title: Text(
                      driver.name,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      '${driver.deliveries} courses aujourd’hui · ${driver.vehicle}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: driver.status == 'En course'
                                ? const Color(0xFF2583D8)
                                : driver.status == 'En ligne'
                                ? const Color(0xFF16865D)
                                : Colors.grey,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          driver.status,
                          style: const TextStyle(fontSize: 12),
                        ),
                        const SizedBox(width: 14),
                        IconButton(
                          onPressed: () =>
                              _snack(context, 'Profil de ${driver.name}'),
                          icon: const Icon(Icons.chevron_right),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _missionTile(
    BuildContext context,
    AdminOrder order, {
    bool pending = false,
  }) {
    final driver = order.driver == null
        ? null
        : store.drivers.cast<AdminDriver?>().firstWhere(
            (item) => item?.name == order.driver,
            orElse: () => null,
          );
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        backgroundColor: pending
            ? const Color(0xFFFFF4D8)
            : const Color(0xFFE8F1FF),
        child: Icon(
          Icons.two_wheeler,
          color: pending ? const Color(0xFFD97706) : Colors.blue.shade700,
        ),
      ),
      title: Text(
        order.id,
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
      subtitle: Text('${order.customer} · ${order.zone} · ${order.items}'),
      trailing: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (driver != null)
            LabelPill(label: driver.name, color: const Color(0xFF2583D8)),
          OutlinedButton(
            onPressed: () => _assignDialog(context, order),
            child: Text(pending ? 'Affecter' : 'Réaffecter'),
          ),
        ],
      ),
    );
  }

  Future<void> _assignDialog(BuildContext context, AdminOrder order) async {
    final available = store.drivers.where(
      (driver) =>
          driver.documentsVerified &&
          (driver.status == 'En ligne' || driver.name == order.driver),
    );
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Affecter ${order.id}'),
        content: SizedBox(
          width: 420,
          child: available.isEmpty
              ? const EmptyState(
                  icon: Icons.person_off_outlined,
                  message: 'Aucun livreur disponible. Vérifiez la disponibilité et les documents de la flotte.',
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final driver in available)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(child: Text(driver.initials)),
                        title: Text(driver.name),
                        subtitle: Text(
                          '${driver.vehicle} · ★ ${driver.rating}',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () {
                          store.assignDriver(order, driver);
                          Navigator.pop(dialogContext);
                          _snack(
                            context,
                            '${order.id} affectée à ${driver.name}',
                          );
                        },
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Fermer'),
          ),
        ],
      ),
    );
  }
}

class DriversPage extends StatelessWidget {
  const DriversPage({required this.store, super.key});
  final AdminStore store;

  @override
  Widget build(BuildContext context) {
    final online = store.drivers
        .where((driver) => driver.status == 'En ligne')
        .length;
    final pending = store.pendingDriverDocuments;
    return PageFrame(
      title: 'Livreurs & conformité',
      subtitle: 'Validez les profils, suivez la disponibilité et les gains de la flotte.',
      actions: [
        OutlinedButton.icon(
          onPressed: () =>
              _snack(context, 'Export de la flotte préparé en démo'),
          icon: const Icon(Icons.download_outlined, size: 18),
          label: const Text('Exporter'),
        ),
        FilledButton.icon(
          onPressed: () =>
              _snack(context, 'Nouvelle candidature ouverte en démo'),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Ajouter un livreur'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              StatCard(
                label: 'Livreurs actifs',
                value: '$online',
                icon: Icons.two_wheeler,
                color: const Color(0xFF16865D),
              ),
              StatCard(
                label: 'En course',
                value:
                    '${store.drivers.where((driver) => driver.status == 'En course').length}',
                icon: Icons.route_outlined,
                color: const Color(0xFF2583D8),
              ),
              StatCard(
                label: 'Documents à vérifier',
                value: '$pending',
                icon: Icons.verified_user_outlined,
                color: pending == 0
                    ? const Color(0xFF16865D)
                    : const Color(0xFFEAA238),
              ),
              StatCard(
                label: 'Gains à verser',
                value: formatXof(store.amountToPay),
                icon: Icons.payments_outlined,
                color: const Color(0xFF6D5CE7),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Flotte et documents',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 12),
                  for (final driver in store.drivers)
                    _driverRow(context, driver),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _driverRow(BuildContext context, AdminDriver driver) {
    final statusColor = driver.status == 'En ligne'
        ? const Color(0xFF16865D)
        : driver.status == 'En course'
        ? const Color(0xFF2583D8)
        : driver.status == 'En attente'
        ? const Color(0xFFEAA238)
        : const Color(0xFF667085);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: const Color(0xFFFFE9E3),
              child: Text(
                driver.initials,
                style: const TextStyle(
                  color: Color(0xFFF45D3B),
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    driver.name,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${driver.vehicle} · ${driver.phone}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF667085),
                    ),
                  ),
                ],
              ),
            ),
            LabelPill(
              label: driver.documentsVerified
                  ? 'Documents validés'
                  : 'Documents à vérifier',
              color: driver.documentsVerified
                  ? const Color(0xFF16865D)
                  : const Color(0xFFEAA238),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  driver.status,
                  style: TextStyle(
                    color: statusColor,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
                Text(
                  '${driver.deliveries} courses · ${formatXof(driver.earnings)}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFF667085),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 8),
            if (!driver.documentsVerified)
              TextButton(
                onPressed: () => _validateDriver(context, driver),
                child: const Text('Valider'),
              )
            else
              Switch(
                value: driver.status == 'En ligne',
                onChanged: driver.status == 'En course'
                    ? null
                    : (_) => store.toggleDriverAvailability(driver),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _validateDriver(BuildContext context, AdminDriver driver) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Valider ${driver.name} ?'),
        content: const Text(
          'Les documents sont marqués comme vérifiés dans cette démonstration locale.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Valider'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      store.validateDriverDocuments(driver);
      if (context.mounted) {
        _snack(
          context,
          '${driver.name} peut maintenant être affecté à une course',
        );
      }
    }
  }
}

class FinancePage extends StatelessWidget {
  const FinancePage({
    required this.store,
    this.api,
    this.role,
    this.kitchenId,
    super.key,
  });
  final AdminStore store;
  final AdminApiClient? api;
  final String? role;
  final String? kitchenId;

  @override
  Widget build(BuildContext context) {
    if (api != null) {
      if (role?.toUpperCase() != 'ADMIN') {
        return const PageFrame(
          title: 'Finances',
          subtitle: 'Accès réservé au rôle ADMIN.',
          child: PermissionState(
            title: 'Accès finances restreint',
            detail: 'Le Core API réserve les paiements, remboursements et réconciliations aux administrateurs.',
          ),
        );
      }
      return RemoteFinancePage(api: api!, kitchenId: kitchenId);
    }
    final gross = store.transactions
        .where((transaction) => transaction.type == 'Encaissement')
        .fold(0, (total, transaction) => total + transaction.amount);
    final refunds = store.transactions
        .where((transaction) => transaction.type == 'Remboursement')
        .fold(0, (total, transaction) => total + transaction.amount);
    final net = gross - refunds;
    return PageFrame(
      title: 'Finances',
      subtitle: 'Encaissements, remboursements et versements livreurs.',
      actions: [
        OutlinedButton.icon(
          onPressed: () => _snack(context, 'Rapport financier exporté en démo'),
          icon: const Icon(Icons.download_outlined, size: 18),
          label: const Text('Exporter'),
        ),
      ],
      child: Column(
        children: [
          GridView.count(
            crossAxisCount: MediaQuery.sizeOf(context).width < 700 ? 2 : 4,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 1.45,
            children: [
              StatCard(
                label: 'CA brut',
                value: formatXof(gross),
                icon: Icons.trending_up,
                color: const Color(0xFF16865D),
              ),
              StatCard(
                label: 'Net encaissé',
                value: formatXof(net),
                icon: Icons.account_balance,
                color: const Color(0xFF6D5CE7),
              ),
              StatCard(
                label: 'Remboursements',
                value: formatXof(refunds),
                icon: Icons.currency_exchange,
                color: const Color(0xFFD94A55),
              ),
              StatCard(
                label: 'À verser',
                value: formatXof(store.amountToPay),
                icon: Icons.payments_outlined,
                color: const Color(0xFFF59E0B),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                children: [
                  const Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Opérations à traiter',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Text(
                        'Cette semaine',
                        style: TextStyle(
                          color: Color(0xFF667085),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 26),
                  for (final transaction in store.transactions)
                    _transactionTile(context, transaction),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _transactionTile(BuildContext context, AdminTransaction transaction) {
    final isRefund = transaction.type == 'Remboursement';
    final icon = isRefund
        ? Icons.currency_exchange
        : transaction.type == 'Versement livreur'
        ? Icons.two_wheeler
        : transaction.type == 'Achat stock'
        ? Icons.inventory_2_outlined
        : Icons.payments_outlined;
    final iconColor = isRefund
        ? const Color(0xFFD94A55)
        : const Color(0xFFD97706);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: CircleAvatar(
          backgroundColor: isRefund
              ? const Color(0xFFFFE9E3)
              : const Color(0xFFFFF4D8),
          child: Icon(icon, color: iconColor),
        ),
        title: Text(
          '${transaction.label} · ${transaction.reference}',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text('${transaction.detail} · ${transaction.time}'),
        trailing: Wrap(
          spacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              formatXof(transaction.amount),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            LabelPill(
              label: transaction.status.label,
              color: transaction.status.color,
            ),
            if (transaction.status == FinanceOperationStatus.pending)
              OutlinedButton(
                onPressed: () {
                  store.settleTransaction(transaction);
                  _snack(context, '${transaction.label} traité en démo');
                },
                child: Text(isRefund ? 'Valider' : 'Payer'),
              ),
          ],
        ),
      ),
    );
  }
}

class RemoteFinancePage extends StatefulWidget {
  const RemoteFinancePage({required this.api, this.kitchenId, super.key});

  final AdminApiClient api;
  final String? kitchenId;

  @override
  State<RemoteFinancePage> createState() => _RemoteFinancePageState();
}

class _RemoteFinancePageState extends State<RemoteFinancePage> {
  late final AdminFinanceController controller;

  @override
  void initState() {
    super.initState();
    controller = AdminFinanceController(widget.api, kitchenId: widget.kitchenId)
      ..load();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) {
      final summary = controller.summary;
      return PageFrame(
        title: 'Finances',
        subtitle: 'Flux confirmés du registre · listes datées à leur création',
        actions: [
          DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: controller.selection.preset,
              onChanged: controller.loading
                  ? null
                  : (value) {
                      if (value != null) controller.selectPeriod(value);
                    },
              items: const [
                DropdownMenuItem(value: 'today', child: Text('Jour métier')),
                DropdownMenuItem(value: '7d', child: Text('7 jours')),
                DropdownMenuItem(value: '30d', child: Text('30 jours')),
                DropdownMenuItem(value: '90d', child: Text('90 jours')),
              ],
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: controller.loading ? null : controller.load,
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('Actualiser'),
          ),
        ],
        child: controller.loading && summary == null
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(40),
                  child: CircularProgressIndicator(),
                ),
              )
            : controller.error != null && summary == null
            ? ErrorState(
                title: 'Finances indisponibles',
                detail: controller.error!,
                onRetry: controller.load,
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.kitchenId == null)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 14),
                      child: PermissionState(
                        title: 'Toutes les cuisines',
                        detail: 'Le compte ADMIN consulte la synthèse globale ; aucune cuisine n’est sélectionnée.',
                      ),
                    ),
                  if (summary != null) _summaryCards(summary),
                  const SizedBox(height: 8),
                  Text(
                    summary?.period?.label ?? 'Période serveur indisponible',
                    style: const TextStyle(
                      color: Color(0xFF667085),
                      fontSize: 12,
                    ),
                  ),
                  Text(
                    reportSync(summary?.generatedAt),
                    style: const TextStyle(
                      color: Color(0xFF667085),
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Encaissements et remboursements : date de confirmation au registre. Les listes ci-dessous utilisent la date de création des tentatives/demandes.',
                    style: TextStyle(color: Color(0xFF667085), fontSize: 12),
                  ),
                  const SizedBox(height: 18),
                  _reconciliationCard(),
                  const SizedBox(height: 18),
                  _paymentsCard(),
                  const SizedBox(height: 18),
                  _refundsCard(),
                  const SizedBox(height: 18),
                  PayoutsPanel(api: widget.api),
                  if (controller.error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        controller.error!,
                        style: const TextStyle(color: Color(0xFFD94A55)),
                      ),
                    ),
                ],
              ),
      );
    },
  );

  Widget _summaryCards(AdminFinanceSnapshot summary) => GridView.count(
    crossAxisCount: MediaQuery.sizeOf(context).width < 700 ? 2 : 4,
    crossAxisSpacing: 12,
    mainAxisSpacing: 12,
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    childAspectRatio: 1.45,
    children: [
      StatCard(
        label: 'Encaissements confirmés',
        value: formatXof(summary.grossCollected),
        icon: Icons.trending_up,
        color: const Color(0xFF16865D),
      ),
      StatCard(
        label: 'Net de la période',
        value: formatXof(summary.netCollected),
        icon: Icons.account_balance,
        color: const Color(0xFF6D5CE7),
      ),
      StatCard(
        label: 'Remboursements confirmés',
        value: formatXof(summary.refunded),
        icon: Icons.currency_exchange,
        color: const Color(0xFFD94A55),
      ),
      StatCard(
        label: 'Demandes en attente',
        value: formatXof(summary.pendingRefundAmount),
        trend: 'Demandes créées sur la période',
        icon: Icons.schedule,
        color: const Color(0xFFEAA238),
      ),
    ],
  );

  Widget _reconciliationCard() {
    final issues = controller.reconciliation
        .where((item) => item.issues.isNotEmpty)
        .toList(growable: false);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Réconciliation des paiements',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
                Text(
                  '${issues.length} anomalie(s) sur cette page',
                  style: TextStyle(
                    color: issues.isEmpty
                        ? const Color(0xFF16865D)
                        : const Color(0xFFD94A55),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              onChanged: (value) => controller.searchChanged(
                controller.reconciliationQuery,
                value,
              ),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Paiement, commande, prestataire ou statut…',
              ),
            ),
            AdminPaginationBar(
              query: controller.reconciliationQuery,
              shown: controller.reconciliation.length,
              loading: controller.loading,
              error: controller.error,
              onPage: (page) =>
                  controller.goToPage(controller.reconciliationQuery, page),
            ),
            if (controller.reconciliation.isEmpty)
              const EmptyState(
                icon: Icons.fact_check_outlined,
                message: 'Aucun paiement à réconcilier sur la période.',
              ),
            if (controller.reconciliation.isNotEmpty && issues.isEmpty)
              const ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  Icons.verified_outlined,
                  color: Color(0xFF16865D),
                ),
                title: Text('Aucune anomalie détectée sur cette page'),
                subtitle: Text(
                  'Ce résultat ne valide pas les autres pages de la période.',
                ),
              ),
            for (final item in issues)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.warning_amber_outlined,
                  color: Color(0xFFD94A55),
                ),
                title: Text(
                  '${item.payment.id} · ${formatXof(item.payment.amount)}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(item.issues.join(' · ')),
                trailing: LabelPill(
                  label: item.payment.status,
                  color: const Color(0xFFD94A55),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _paymentsCard() => _financeRecordsCard(
    title: 'Paiements',
    query: controller.paymentsQuery,
    emptyMessage: 'Aucun paiement enregistré sur la période.',
    icon: Icons.payments_outlined,
    children: [
      for (final payment in controller.payments)
        ListTile(
          contentPadding: EdgeInsets.zero,
          onTap: () => _openOrder(payment.orderId),
          leading: const Icon(
            Icons.payments_outlined,
            color: Color(0xFF16865D),
          ),
          title: Text(
            '${formatXof(payment.amount)} · ${payment.providerLabel}',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: Text(
            '${payment.orderId} · ${payment.createdAt?.toLocal().toString().substring(0, 16) ?? '—'}',
          ),
          trailing: LabelPill(
            label: payment.status,
            color: const Color(0xFF16865D),
          ),
        ),
    ],
  );

  Widget _refundsCard() => _financeRecordsCard(
    title: 'Remboursements',
    query: controller.refundsQuery,
    emptyMessage: 'Aucun remboursement enregistré sur la période.',
    icon: Icons.currency_exchange,
    children: [
      for (final refund in controller.refunds)
        ListTile(
          contentPadding: EdgeInsets.zero,
          onTap: () => _openOrder(refund.orderId),
          leading: const Icon(
            Icons.currency_exchange,
            color: Color(0xFFD94A55),
          ),
          title: Text(
            '${formatXof(refund.amount)} · ${refundStatusLabel(refund.status)}',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: Text('${refund.orderId} · ${refund.reason}'),
          trailing:
              refund.status == 'MANUAL_REQUIRED' &&
                  widget.api.allows('finance.refund')
              ? FilledButton.tonal(
                  key: ValueKey('confirm-refund-${refund.id}'),
                  onPressed: () => _confirmManualRefund(refund),
                  child: const Text('Confirmer'),
                )
              : refund.lastError.isEmpty
              ? null
              : Tooltip(
                  message: refund.lastError,
                  child: const Icon(
                    Icons.error_outline,
                    color: Color(0xFFD94A55),
                  ),
                ),
        ),
    ],
  );

  /// PayDunya has no refund API: the operator executes the transfer, then
  /// records its reference here. The server enforces four-eyes and uniqueness.
  Future<void> _confirmManualRefund(AdminRefundRecord refund) async {
    // Dialogs own their controllers: valid during the closing animation.
    final externalReference = await showDialog<String>(
      context: context,
      builder: (_) => TextPromptDialog(
        title: 'Confirmer le remboursement · ${formatXof(refund.amount)}',
        detail: 'Exécutez d’abord le transfert hors plateforme. Vous ne pouvez pas confirmer un remboursement que vous avez demandé.',
        label: 'Référence de l’opération externe',
        action: 'Continuer',
        multiline: false,
      ),
    );
    if (externalReference == null || !mounted) return;
    final checkNote = await showDialog<String>(
      context: context,
      builder: (_) => const TextPromptDialog(
        title: 'Note de contrôle',
        label: 'Ce qui a été vérifié (journalisé)',
        action: 'Confirmer le remboursement',
      ),
    );
    if (checkNote == null || !mounted) return;
    try {
      await widget.api.post(
        '/admin/refunds/${refund.id}/confirm-manual',
        body: {'externalReference': externalReference, 'note': checkNote},
        authenticated: true,
        idempotencyKey: widget.api.newMutationKey(),
      );
      if (mounted) _snack(context, 'Remboursement confirmé.');
      await controller.load();
    } catch (exception) {
      if (mounted) {
        _snack(
          context,
          exception is AdminApiException
              ? exception.message
              : 'Confirmation impossible.',
        );
      }
    }
  }

  Future<void> _openOrder(String orderId) async {
    AdminOrderDetail detail;
    try {
      detail = await widget.api.fetchOrderDetail(orderId);
    } catch (exception) {
      if (mounted) {
        _snack(
          context,
          exception is AdminApiException
              ? exception.message
              : 'Détail financier indisponible',
        );
      }
      return;
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Détail financier · ${detail.order.id}'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  detail.order.customer,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                Text(
                  '${detail.order.items} · ${formatXof(detail.order.total)}',
                ),
                const SizedBox(height: 12),
                Text(
                  'Paiement : ${detail.order.paymentStatus} · ${detail.paymentMethod}',
                ),
                Text('Commande : ${detail.order.status}'),
                const SizedBox(height: 12),
                const Text(
                  'Paiements',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                for (final payment in detail.payments)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${formatXof(_intValue(payment['amount']))} · ${payment['status'] ?? '—'}',
                    ),
                    subtitle: Text(
                      '${payment['provider'] ?? '—'} · ${payment['id'] ?? '—'}',
                    ),
                  ),
                const Text(
                  'Remboursements',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                if (detail.refunds.isEmpty)
                  const Text(
                    'Aucun remboursement.',
                    style: TextStyle(color: Color(0xFF667085)),
                  ),
                for (final refund in detail.refunds)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${formatXof(_intValue(refund['amount']))} · ${refund['status'] ?? '—'}',
                    ),
                    subtitle: Text(
                      '${refund['reason'] ?? '—'} · ${refund['id'] ?? '—'}',
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Fermer'),
          ),
        ],
      ),
    );
  }

  Widget _financeRecordsCard({
    required AdminListQuery query,
    required String title,
    required String emptyMessage,
    required IconData icon,
    required List<Widget> children,
  }) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          TextField(
            onChanged: (value) => controller.searchChanged(query, value),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Référence, commande, statut ou motif/prestataire…',
            ),
          ),
          AdminPaginationBar(
            query: query,
            shown: children.length,
            loading: controller.loading,
            error: controller.error,
            onPage: (page) => controller.goToPage(query, page),
          ),
          if (children.isEmpty) EmptyState(icon: icon, message: emptyMessage),
          ...children,
        ],
      ),
    ),
  );
}

class ClientsPage extends StatefulWidget {
  const ClientsPage({required this.store, super.key});
  final AdminStore store;

  @override
  State<ClientsPage> createState() => _ClientsPageState();
}

class _ClientsPageState extends State<ClientsPage> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final customers = widget.store.customers.where((customer) {
      final needle = query.toLowerCase();
      return needle.isEmpty ||
          customer.name.toLowerCase().contains(needle) ||
          customer.email.toLowerCase().contains(needle) ||
          customer.city.toLowerCase().contains(needle);
    });
    return PageFrame(
      title: 'Clients & CRM',
      subtitle: 'Comprenez vos clients et accompagnez chaque demande.',
      actions: [
        OutlinedButton.icon(
          onPressed: () => _snack(context, 'Import clients préparé en démo'),
          icon: const Icon(Icons.upload_file_outlined, size: 18),
          label: const Text('Importer'),
        ),
        FilledButton.icon(
          onPressed: () => _snack(context, 'Export CRM préparé en démo'),
          icon: const Icon(Icons.download_outlined, size: 18),
          label: const Text('Exporter'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              StatCard(
                label: 'Clients actifs',
                value: '${widget.store.activeCustomers}',
                icon: Icons.people_outline,
                color: const Color(0xFF16865D),
              ),
              StatCard(
                label: 'À relancer',
                value: '${widget.store.pendingFollowUps}',
                icon: Icons.mark_email_unread_outlined,
                color: const Color(0xFFEAA238),
              ),
              StatCard(
                label: 'Commandes clients',
                value:
                    '${widget.store.customers.fold(0, (total, customer) => total + customer.orders)}',
                icon: Icons.shopping_bag_outlined,
                color: const Color(0xFF2583D8),
              ),
              StatCard(
                label: 'Consentements marketing',
                value:
                    '${widget.store.customers.where((customer) => customer.marketingOptIn).length}',
                icon: Icons.campaign_outlined,
                color: const Color(0xFF6D5CE7),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                children: [
                  TextField(
                    onChanged: (value) => setState(() => query = value),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Rechercher un nom, un email ou une zone…',
                    ),
                  ),
                  const Divider(height: 28),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Base clients',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Text(
                        '${customers.length} résultat(s)',
                        style: const TextStyle(
                          color: Color(0xFF667085),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  for (final customer in customers)
                    _customerRow(context, customer),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _customerRow(BuildContext context, AdminCustomer customer) {
    final color = customer.segment == 'VIP'
        ? const Color(0xFF6D5CE7)
        : customer.segment == 'À relancer'
        ? const Color(0xFFEAA238)
        : const Color(0xFF16865D);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: CircleAvatar(
          backgroundColor: const Color(0xFFFFE9E3),
          child: Text(
            customer.name.substring(0, 1),
            style: const TextStyle(
              color: Color(0xFFF45D3B),
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        title: Text(
          customer.name,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        subtitle: Text(
          '${customer.email} · ${customer.city} · ${customer.orders} commandes',
        ),
        trailing: Wrap(
          spacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            LabelPill(label: customer.segment, color: color),
            if (customer.followUp)
              OutlinedButton(
                onPressed: () {
                  widget.store.toggleCustomerFollowUp(customer);
                  _snack(
                    context,
                    '${customer.name} retiré de la liste à relancer',
                  );
                },
                child: const Text('Relance planifiée'),
              )
            else
              TextButton(
                onPressed: () {
                  widget.store.toggleCustomerFollowUp(customer);
                  _snack(context, '${customer.name} ajouté aux relances');
                },
                child: const Text('Relancer'),
              ),
          ],
        ),
      ),
    );
  }
}

class MarketingPage extends StatelessWidget {
  const MarketingPage({required this.store, super.key});
  final AdminStore store;

  @override
  Widget build(BuildContext context) => PageFrame(
    title: 'Marketing',
    subtitle: 'Animez la communauté et mesurez vos campagnes.',
    actions: [
      FilledButton.icon(
        onPressed: () {
          store.addCampaign(
            AdminCampaign(
              name: 'Nouvelle campagne démo',
              channel: 'Push',
              audience: 'Clients actifs',
              status: 'Brouillon',
              reach: store.activeCustomers,
              openRate: 0,
              conversions: 0,
            ),
          );
          _snack(context, 'Campagne ajoutée en brouillon');
        },
        icon: const Icon(Icons.add, size: 18),
        label: const Text('Nouvelle campagne'),
      ),
    ],
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            StatCard(
              label: 'Campagnes actives',
              value: '${store.activeCampaigns}',
              icon: Icons.campaign_outlined,
              color: const Color(0xFFF45D3B),
            ),
            StatCard(
              label: 'Audience cumulée',
              value:
                  '${store.campaigns.fold(0, (total, campaign) => total + campaign.reach)}',
              icon: Icons.groups_outlined,
              color: const Color(0xFF2583D8),
            ),
            StatCard(
              label: 'Conversions',
              value:
                  '${store.campaigns.fold(0, (total, campaign) => total + campaign.conversions)}',
              icon: Icons.insights_outlined,
              color: const Color(0xFF16865D),
            ),
          ],
        ),
        const SizedBox(height: 18),
        for (final campaign in store.campaigns)
          Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  const CircleAvatar(
                    backgroundColor: Color(0xFFFFE9E3),
                    child: Icon(
                      Icons.campaign_outlined,
                      color: Color(0xFFF45D3B),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          campaign.name,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${campaign.channel} · ${campaign.audience} · ${campaign.reach} destinataires',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF667085),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      LabelPill(
                        label: campaign.status,
                        color: campaign.status == 'Active'
                            ? const Color(0xFF16865D)
                            : const Color(0xFFEAA238),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        campaign.openRate == 0
                            ? '—'
                            : '${(campaign.openRate * 100).toStringAsFixed(1)} % ouverture',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton(
                    onPressed: () {
                      store.toggleCampaign(campaign);
                      _snack(context, '${campaign.name} : ${campaign.status}');
                    },
                    child: Text(
                      campaign.status == 'Brouillon'
                          ? 'Activer'
                          : campaign.status == 'Active'
                          ? 'Mettre en pause'
                          : 'Reprendre',
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}

class PersonnelPage extends StatelessWidget {
  const PersonnelPage({required this.store, super.key});
  final AdminStore store;

  @override
  Widget build(BuildContext context) => PageFrame(
    title: 'Personnel & accès',
    subtitle: 'Gérez les équipes, rôles et permissions du réseau.',
    actions: [
      FilledButton.icon(
        onPressed: () {
          store.inviteStaff(
            AdminStaffMember(
              name: 'Nouveau membre démo',
              initials: 'NM',
              role: 'Opérateur',
              scope: 'À affecter',
              status: 'En attente',
            ),
          );
          _snack(context, 'Invitation ajoutée en attente');
        },
        icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
        label: const Text('Inviter un membre'),
      ),
    ],
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            StatCard(
              label: 'Membres actifs',
              value:
                  '${store.staffMembers.where((member) => member.status == 'Actif').length}',
              icon: Icons.groups_outlined,
              color: const Color(0xFF16865D),
            ),
            StatCard(
              label: 'Invitations en attente',
              value: '${store.pendingStaffInvites}',
              icon: Icons.mail_outline,
              color: const Color(0xFFEAA238),
            ),
            StatCard(
              label: 'Rôles configurés',
              value:
                  '${store.staffMembers.map((member) => member.role).toSet().length}',
              icon: Icons.admin_panel_settings_outlined,
              color: const Color(0xFF6D5CE7),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Membres et périmètres',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                for (final member in store.staffMembers)
                  _staffRow(context, member),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  Widget _staffRow(BuildContext context, AdminStaffMember member) {
    final pending = member.status == 'En attente';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: const Color(0xFFE8F1FF),
              child: Text(
                member.initials,
                style: const TextStyle(
                  color: Color(0xFF2583D8),
                  fontWeight: FontWeight.bold,
                  fontSize: 11,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    member.name,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  Text(
                    '${member.role} · ${member.scope}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF667085),
                    ),
                  ),
                ],
              ),
            ),
            LabelPill(
              label: member.status,
              color: pending
                  ? const Color(0xFFEAA238)
                  : member.status == 'Actif'
                  ? const Color(0xFF16865D)
                  : const Color(0xFFD94A55),
            ),
            const SizedBox(width: 8),
            if (pending)
              OutlinedButton(
                onPressed: () {
                  store.approveStaffInvite(member);
                  _snack(context, '${member.name} activé en démo');
                },
                child: const Text('Approuver'),
              )
            else
              Switch(
                value: member.status == 'Actif',
                onChanged: (_) => store.toggleStaffStatus(member),
              ),
          ],
        ),
      ),
    );
  }
}

class ReportsPage extends StatelessWidget {
  const ReportsPage({required this.store, super.key});
  final AdminStore store;

  @override
  Widget build(BuildContext context) {
    final totalRevenue = store.kitchens.fold<double>(
      0,
      (total, kitchen) => total + kitchen.revenue,
    );
    final issueCount = store.orders
        .where((order) => order.productionStage == ProductionStage.issue)
        .length;
    final deliveryCount = store.orders
        .where(
          (order) =>
              order.status == OrderStatus.delivering ||
              order.status == OrderStatus.delivered,
        )
        .length;
    final maxOrders = store.kitchens.fold<int>(
      0,
      (max, kitchen) => kitchen.orders > max ? kitchen.orders : max,
    );
    return PageFrame(
      title: 'Rapports & analyses',
      subtitle: 'Pilotez la performance commerciale et opérationnelle.',
      actions: [
        OutlinedButton.icon(
          onPressed: () => _snack(context, 'Rapport exporté en démo'),
          icon: const Icon(Icons.download_outlined, size: 18),
          label: const Text('Exporter'),
        ),
        FilledButton.icon(
          onPressed: () => _snack(context, 'Rapport PDF simulé généré'),
          icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
          label: const Text('Générer un rapport'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              StatCard(
                label: 'Commandes suivies',
                value: '${store.orders.length}',
                icon: Icons.shopping_bag_outlined,
                color: const Color(0xFF2583D8),
              ),
              StatCard(
                label: 'CA des cuisines',
                value: formatXof(totalRevenue),
                icon: Icons.trending_up,
                color: const Color(0xFF16865D),
              ),
              StatCard(
                label: 'Livraisons',
                value: '$deliveryCount',
                icon: Icons.route_outlined,
                color: const Color(0xFF6D5CE7),
              ),
              StatCard(
                label: 'Incidents production',
                value: '$issueCount',
                icon: Icons.warning_amber_outlined,
                color: issueCount == 0
                    ? const Color(0xFF16865D)
                    : const Color(0xFFEAA238),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Commandes par cuisine',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                  const SizedBox(height: 20),
                  for (final kitchen in store.kitchens)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 18),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 130,
                            child: Text(
                              kitchen.name.replaceFirst('MIADOUNOU ', ''),
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(
                                value: maxOrders == 0
                                    ? 0
                                    : kitchen.orders / maxOrders,
                                minHeight: 12,
                                color: const Color(0xFFF45D3B),
                                backgroundColor: const Color(0xFFFFE9E3),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            '${kitchen.orders}',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Card(
            child: Column(
              children: [
                _reportRow(
                  context,
                  Icons.payments_outlined,
                  'Rapport ventes quotidien',
                  'CA, panier moyen, commandes et remboursements',
                ),
                _reportRow(
                  context,
                  Icons.route_outlined,
                  'Rapport opérations',
                  'Temps de préparation, livraisons et incidents',
                ),
                _reportRow(
                  context,
                  Icons.people_outline,
                  'Rapport CRM',
                  'Segments, clients actifs et relances à effectuer',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _reportRow(
    BuildContext context,
    IconData icon,
    String title,
    String subtitle,
  ) => ListTile(
    leading: Icon(icon, color: const Color(0xFFF45D3B)),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
    subtitle: Text(subtitle),
    trailing: IconButton(
      onPressed: () => _snack(context, '$title téléchargé en démo'),
      icon: const Icon(Icons.download_outlined),
    ),
  );
}

class AiPage extends StatefulWidget {
  const AiPage({super.key});
  @override
  State<AiPage> createState() => _AiPageState();
}

class _AiPageState extends State<AiPage> {
  final messages = <String>[
    'Bonjour Jean, je peux vous aider à analyser les commandes, le stock ou la performance des cuisines.',
  ];
  final controller = TextEditingController();

  @override
  Widget build(BuildContext context) {
    return PageFrame(
      title: 'Assistant IA',
      subtitle: 'Un copilote opérationnel pour interroger vos données de démonstration.',
      child: SizedBox(
        height: 520,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    children: [
                      for (final message in messages)
                        Align(
                          alignment: message == messages.first
                              ? Alignment.centerLeft
                              : Alignment.centerRight,
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.all(14),
                            constraints: const BoxConstraints(maxWidth: 600),
                            decoration: BoxDecoration(
                              color: message == messages.first
                                  ? const Color(0xFFF2F4F7)
                                  : const Color(0xFFFFE9E3),
                              borderRadius: BorderRadius.circular(15),
                            ),
                            child: Text(message),
                          ),
                        ),
                    ],
                  ),
                ),
                const Divider(),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: controller,
                        onSubmitted: (_) => _send(),
                        decoration: const InputDecoration(
                          hintText:
                              'Ex. Pourquoi le stock de gingembre est-il bas ?',
                          border: InputBorder.none,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: _send,
                      icon: const Icon(
                        Icons.send_rounded,
                        color: Color(0xFFF45D3B),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _send() {
    final text = controller.text.trim();
    if (text.isEmpty) return;
    setState(() {
      messages.add(text);
      messages.add(
        'Analyse locale : ${text.toLowerCase().contains('stock') ? 'le gingembre est sous son seuil minimum de 5 kg. Je recommande une réception de 8 kg.' : 'les commandes progressent de 12,8 % cette semaine, avec un temps moyen de préparation de 28 minutes.'}',
      );
      controller.clear();
    });
  }
}

class AuditPage extends StatelessWidget {
  const AuditPage({required this.store, super.key});
  final AdminStore store;

  @override
  Widget build(BuildContext context) {
    final warnings = store.auditLogs
        .where((event) => event.severity != AuditSeverity.info)
        .length;
    return PageFrame(
      title: 'Audit & sécurité',
      subtitle: 'Suivez les interventions sensibles et la traçabilité du back-office.',
      actions: [
        OutlinedButton.icon(
          onPressed: store.auditLogs.isEmpty
              ? null
              : () {
                  store.clearAuditLogs();
                  _snack(context, 'Journal local vidé en démo');
                },
          icon: const Icon(Icons.delete_sweep_outlined, size: 18),
          label: const Text('Vider le journal'),
        ),
        FilledButton.icon(
          onPressed: () => _snack(context, 'Export d’audit préparé en démo'),
          icon: const Icon(Icons.download_outlined, size: 18),
          label: const Text('Exporter'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              StatCard(
                label: 'Événements tracés',
                value: '${store.auditLogs.length}',
                icon: Icons.fact_check_outlined,
                color: const Color(0xFF2583D8),
              ),
              StatCard(
                label: 'Alertes à examiner',
                value: '$warnings',
                icon: Icons.warning_amber_outlined,
                color: warnings == 0
                    ? const Color(0xFF16865D)
                    : const Color(0xFFEAA238),
              ),
              StatCard(
                label: 'Rôle courant',
                value: store.currentRole,
                icon: Icons.admin_panel_settings_outlined,
                color: const Color(0xFF6D5CE7),
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (!store.isOnline)
            ErrorState(
              title: 'Journal temporairement hors ligne',
              detail: 'Les événements locaux restent consultables. La synchronisation serveur sera reprise à la reconnexion.',
              onRetry: store.simulateNetworkError,
            ),
          if (!store.isOnline) const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Journal des interventions',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 12),
                  if (store.auditLogs.isEmpty)
                    const EmptyState(
                      icon: Icons.fact_check_outlined,
                      message: 'Aucun événement dans le journal local.',
                    ),
                  for (final event in store.auditLogs) _auditRow(event),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _auditRow(AdminAuditEvent event) {
    final color = event.severity == AuditSeverity.critical
        ? const Color(0xFFD94A55)
        : event.severity == AuditSeverity.warning
        ? const Color(0xFFEAA238)
        : const Color(0xFF2583D8);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: .12),
          child: Icon(
            event.severity == AuditSeverity.warning
                ? Icons.warning_amber_outlined
                : Icons.check_circle_outline,
            color: color,
          ),
        ),
        title: Text(
          event.action,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        subtitle: Text('${event.detail} · ${event.actor} · ${event.scope}'),
        trailing: Text(
          event.time,
          style: const TextStyle(fontSize: 11, color: Color(0xFF667085)),
        ),
      ),
    );
  }
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({required this.store, super.key});
  final AdminStore store;

  @override
  Widget build(BuildContext context) => PageFrame(
    title: 'Paramètres',
    subtitle: 'Préférences du back-office, accès et sécurité du compte.',
    actions: [
      OutlinedButton.icon(
        onPressed: () {
          store.resetSettings();
          _snack(context, 'Préférences réinitialisées');
        },
        icon: const Icon(Icons.restart_alt, size: 18),
        label: const Text('Réinitialiser'),
      ),
      FilledButton.icon(
        onPressed: store.simulateNetworkError,
        icon: Icon(
          store.isOnline ? Icons.cloud_off_outlined : Icons.cloud_done_outlined,
          size: 18,
        ),
        label: Text(
          store.isOnline ? 'Simuler hors ligne' : 'Rétablir la connexion',
        ),
      ),
    ],
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!store.isOnline)
          ErrorState(
            title: 'Connexion indisponible',
            detail: 'Les changements ne sont pas synchronisés avec le Core API dans cette démonstration.',
            onRetry: store.simulateNetworkError,
          ),
        if (!store.isOnline) const SizedBox(height: 16),
        Card(
          child: Column(
            children: [
              SwitchListTile(
                value: store.notificationsEnabled,
                onChanged: store.toggleNotifications,
                title: const Text(
                  'Notifications opérationnelles',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: const Text(
                  'Recevoir les alertes de commandes, stock et support.',
                ),
              ),
              SwitchListTile(
                value: store.autoRefreshEnabled,
                onChanged: store.toggleAutoRefresh,
                title: const Text('Actualisation automatique'),
                subtitle: const Text(
                  'Synchroniser les indicateurs toutes les 60 secondes.',
                ),
              ),
              SwitchListTile(
                value: store.reducedMotionEnabled,
                onChanged: store.toggleReducedMotion,
                title: const Text('Animations réduites'),
                subtitle: const Text(
                  'Réduire les transitions pour un confort d’utilisation accru.',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Accès et périmètre',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFFE8F7EF),
                    child: Icon(
                      Icons.verified_user_outlined,
                      color: Color(0xFF16865D),
                    ),
                  ),
                  title: Text(
                    store.currentRole,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(store.currentScope),
                  trailing: const LabelPill(
                    label: 'Accès complet',
                    color: Color(0xFF16865D),
                  ),
                ),
                const SizedBox(height: 8),
                const PermissionState(
                  title: 'Exports de données personnelles',
                  detail: 'Une permission Finance/CRM spécifique est requise pour produire ce fichier.',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.shield_outlined),
                title: const Text('Sécurité et sessions'),
                subtitle: const Text(
                  'Dernière connexion : aujourd’hui à 08:42',
                ),
                trailing: const Icon(Icons.chevron_right),
              ),
              ListTile(
                leading: const Icon(Icons.language_outlined),
                title: const Text('Langue et devise'),
                subtitle: const Text('Français · Franc CFA (XOF)'),
                trailing: const Icon(Icons.chevron_right),
              ),
              ListTile(
                leading: const Icon(Icons.help_outline),
                title: const Text('Centre d’aide'),
                subtitle: const Text('Documentation et contact support'),
                trailing: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class StatusText extends StatelessWidget {
  const StatusText({required this.text, super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      color: Color(0xFF16865D),
      fontWeight: FontWeight.bold,
      fontSize: 12,
    ),
  );
}

String _dashboardDate(DateTime value) {
  final local = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(local.day)}/${two(local.month)}/${local.year} à ${two(local.hour)}:${two(local.minute)}';
}

void _snack(BuildContext context, String message) =>
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );

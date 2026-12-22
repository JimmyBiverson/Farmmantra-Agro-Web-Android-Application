import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:farmmantra/app.dart';
import 'package:farmmantra/core/enums/user_role.dart';
import 'package:farmmantra/core/theme/app_colors.dart';
import 'package:farmmantra/features/operations/presentation/field_reports_screen.dart';
import 'package:farmmantra/features/operations/presentation/outlet_work.dart';
import 'package:farmmantra/features/operations/presentation/requests_screen.dart';
import 'package:farmmantra/features/operations/presentation/reviews_targets_screen.dart';
import 'package:farmmantra/models/user.dart';
import 'package:farmmantra/providers/auth_provider.dart';
import 'package:farmmantra/providers/customer_provider.dart';
import 'package:farmmantra/providers/inventory_provider.dart';
import 'package:farmmantra/providers/notification_provider.dart';
import 'package:farmmantra/providers/order_provider.dart';
import 'package:farmmantra/providers/payment_provider.dart';
import 'package:farmmantra/providers/product_provider.dart';
import 'package:farmmantra/screens/franchise/orders/create_order_screen.dart';
import 'package:farmmantra/screens/franchise/orders/order_list_screen.dart';
import 'package:farmmantra/screens/staff/inventory/staff_inventory_screen.dart';
import 'package:farmmantra/screens/staff/orders/staff_order_list_screen.dart';
import 'package:farmmantra/services/api/api_service.dart';
import 'package:farmmantra/services/api/mock_api_service.dart';
import 'package:farmmantra/services/storage/local_storage_service.dart';
import 'package:farmmantra/widgets/common/dashboard_donut.dart';
import 'package:farmmantra/widgets/common/dashboard_ui.dart';
import 'package:farmmantra/widgets/common/product_catalog_views.dart';
import 'package:farmmantra/widgets/common/workspace_drawer.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RoleApi extends MockApiService {
  _RoleApi(this.role, this.outlet);

  final UserRole role;
  final String? outlet;
  late String _email;

  Map<String, dynamic> get _profile => {
    'id': '1',
    'name': 'Alex Kato',
    'email': _email,
    'role': role.name,
    if (outlet != null) 'outlet_type': outlet,
    if (outlet != null) 'franchise_name': 'Mukono Outlet',
  };

  @override
  Future<Map<String, dynamic>> getStaffDashboardStats() async => {
    'open_order_counts': {
      'total': 24,
      'awaiting_review': 8,
      'in_progress': 10,
      'dispatched': 6,
    },
    'summary': {'overdue_dispatch_orders': 3, 'low_stock_products': 5},
  };

  @override
  Future<Map<String, dynamic>> login(String email, String password) async {
    _email = email;
    return {'token': 'dashboard-test-token', 'user': _profile};
  }

  @override
  Future<User> getProfile() async => User.fromJson(_profile);
}

const _summary = {
  'stock_value': 42800000,
  'outstanding': 6400000,
  'oldest_outstanding_days': 16,
  'overdue_amount': 1800000,
  'monthly_margin': 3200000,
  'monthly_sales': 16800000,
  'payments_month': 8600000,
  'payments_today': 1200000,
  'pending_order_reviews': 5,
  'pending_return_reviews': 2,
  'pending_requests': 3,
  'monthly_expenses': 6800000,
  'monthly_budget': 10000000,
  'budget_used_percentage': 68,
  'approved_funds': 3,
  'pending_expenses': 8,
  'pending_invoices': [
    {'id': 7, 'order_number': 'ORD-10487'},
  ],
  'activity_totals': [
    {
      'period': 'This week',
      'verified': 8,
      'planned': 12,
      'retail_verified': 4,
      'retail_planned': 6,
    },
    {
      'period': 'This month',
      'verified': 25,
      'planned': 32,
      'retail_verified': 12,
      'retail_planned': 18,
    },
    {
      'period': 'Last week',
      'verified': 7,
      'planned': 9,
      'retail_verified': 3,
      'retail_planned': 4,
    },
  ],
  'outlets_checked': 7,
  'outlets_total': 10,
  'stock_check_outlets': [
    {'id': 1, 'name': 'Mukono', 'check_id': 42, 'variances': 2},
    {'id': 2, 'name': 'Jinja', 'check_id': 41, 'variances': 0},
    {'id': 3, 'name': 'Mbale', 'variances': null},
  ],
  'office_sales_today': 2400000,
  'office_sales_count_today': 12,
  'office_sales_by_tier': {'retailer': 1600000, 'farmer': 800000},
  'office_stock_skus': 38,
  'office_low_stock': 3,
  'office_recent_sales': [
    {
      'id': 8,
      'sale_number': 'INV-772',
      'sale_date': '2026-11-19',
      'final_amount': 840000,
    },
  ],
  'stock_in_today': 420,
  'stock_out_today': 318,
  'ready_to_dispatch': 5,
  'incoming_returns': 2,
  'expiring_batches': [
    {'sku': 'FUN-CAP-500G', 'batch': 'CAP-028', 'expires_at': '2026-12-19'},
  ],
  'achievements': {
    'weekly': {'percentage': 76},
    'monthly': {'percentage': 82},
    'yearly': {'percentage': 91},
  },
  'top_customers': [
    {'name': 'Greenfield Retailers', 'total': 2500000},
  ],
};

http.Client _client() => MockClient((request) async {
  final data = request.url.path.endsWith('/operations/dashboard')
      ? _summary
      : <Map<String, dynamic>>[];
  return http.Response(
    jsonEncode({'data': data}),
    200,
    headers: {'content-type': 'application/json'},
  );
});

void main() {
  setUpAll(() async {
    final directory = Platform.environment['FARMMANTRA_PREVIEW_FONTS'];
    if (directory == null) return;
    final loader = FontLoader('Roboto');
    for (final weight in ['regular', 'medium', 'bold', 'black']) {
      loader.addFont(
        File(
          '$directory/roboto-$weight.ttf',
        ).readAsBytes().then(ByteData.sublistView),
      );
    }
    await loader.load();
    final icons = FontLoader('MaterialIcons');
    icons.addFont(
      File(
        '$directory/materialicons-regular.otf',
      ).readAsBytes().then(ByteData.sublistView),
    );
    await icons.load();
  });

  testWidgets(
    'workspace drawer slides from the left and closes via the scrim',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 580));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: AppBar(title: const Text('Farmmantra')),
            drawer: WorkspaceDrawer(
              role: 'Warehouse',
              tabs: const [
                BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Home'),
              ],
              activeTab: 0,
              onTabSelected: (_) {},
            ),
          ),
        ),
      );

      final panel = find.byType(Drawer);
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      expect(tester.getTopLeft(panel).dx, lessThan(0));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(panel).dx, 0);

      await tester.tapAt(const Offset(380, 300));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      expect(tester.getTopLeft(panel).dx, lessThan(0));
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
    },
  );

  const roles = [
    (UserRole.franchisePartner, 'own', 'Own Outlet'),
    (UserRole.franchisePartner, 'appointed', 'Appointed Franchise'),
    (UserRole.salesHead, null, 'Sales & Marketing Head'),
    (UserRole.fieldAgronomist, null, 'Field Agronomist'),
    (UserRole.operationsManager, null, 'Operations Manager'),
    (UserRole.warehouse, null, 'Warehouse'),
    (UserRole.financeDepartment, null, 'Finance'),
    (UserRole.officeSales, null, 'Office Sales'),
    (UserRole.farmmantraStaff, null, 'Farmmantra Staff'),
    (UserRole.systemAdministrator, null, 'System Administrator'),
  ];

  for (final (role, outlet, title) in roles) {
    testWidgets(
      '$title renders its live dashboard at mobile width',
      (tester) => http.runWithClient(() async {
        tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        SharedPreferences.setMockInitialValues({});
        FlutterSecureStorage.setMockInitialValues({});
        final api = _RoleApi(role, outlet);
        final storage = LocalStorageService();
        await storage.initialize();
        final auth = AuthProvider(apiService: api, storage: storage);
        addTearDown(auth.dispose);
        expect(
          await auth.login('dashboard@example.test', 'test-password'),
          isTrue,
        );
        auth.completeIntro();
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final preview = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: preview,
            child: MultiProvider(
              providers: [
                Provider<ApiService>.value(value: api),
                ChangeNotifierProvider<AuthProvider>.value(value: auth),
                ChangeNotifierProvider(
                  create: (_) => ProductProvider(apiService: api),
                ),
                ChangeNotifierProvider(
                  create: (_) => OrderProvider(apiService: api),
                ),
                ChangeNotifierProvider(
                  create: (_) => InventoryProvider(apiService: api),
                ),
                ChangeNotifierProvider(
                  create: (_) => PaymentProvider(apiService: api),
                ),
                ChangeNotifierProvider(
                  create: (_) => CustomerProvider(apiService: api),
                ),
                ChangeNotifierProvider(
                  create: (_) => NotificationProvider(apiService: api),
                ),
              ],
              child: const FarmmantraApp(),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();

        final greeting = find.byWidgetPredicate(
          (widget) => widget is DashboardGreeting && widget.role == title,
        );
        expect(greeting, findsOneWidget);
        expect(find.byType(DashboardChartPair), findsOneWidget);
        expect(find.byType(AppBar), findsOneWidget);
        final bar = tester.widget<AppBar>(find.byType(AppBar));
        final barTheme = Theme.of(
          tester.element(find.byType(AppBar)),
        ).appBarTheme;
        expect(
          bar.backgroundColor ?? barTheme.backgroundColor,
          AppColors.primaryGreen,
        );
        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.byIcon(Icons.notifications_outlined),
          ),
          findsAtLeastNWidgets(1),
        );
        expect(tester.takeException(), isNull);
        await _savePreview(tester, preview, outlet ?? role.name);

        final openDrawer = find.byTooltip('Open navigation menu');
        final drawer = find.byType(WorkspaceDrawer);
        Finder drawerTile(String label) => find.descendant(
          of: drawer,
          matching: find.widgetWithText(ListTile, label),
        );
        expect(openDrawer, findsOneWidget);
        await tester.tap(openDrawer);
        await tester.pumpAndSettle();
        expect(drawer, findsOneWidget);
        expect(tester.widget<WorkspaceDrawer>(drawer).role, title);
        expect(tester.widget<ListTile>(drawerTile('Home')).selected, isTrue);
        if (outlet != null) {
          expect(
            tester
                .widget<WorkspaceDrawer>(drawer)
                .shortcuts
                .any((shortcut) => shortcut.label == 'Request funds'),
            outlet == 'own',
          );
        }
        if (role == UserRole.warehouse) {
          expect(drawerTile('Returns'), findsOneWidget);
          await _savePreview(tester, preview, 'warehouse-drawer');
          await tester.tap(drawerTile('Orders'));
          await tester.pumpAndSettle();
          expect(drawer, findsNothing);
          expect(find.byType(StaffOrderListScreen), findsOneWidget);
          await tester.tap(openDrawer);
          await tester.pumpAndSettle();
          expect(
            tester.widget<ListTile>(drawerTile('Orders')).selected,
            isTrue,
          );
          await tester.tap(drawerTile('Home'));
        } else if (role == UserRole.farmmantraStaff) {
          await tester.binding.handlePopRoute();
        } else {
          await tester.tap(
            find.descendant(of: drawer, matching: find.byType(CloseButton)),
          );
        }
        await tester.pumpAndSettle();
        expect(drawer, findsNothing);
        expect(greeting, findsOneWidget);

        if (outlet != null) {
          await tester.tap(find.text('82%'));
          await tester.pumpAndSettle();
          expect(find.byType(TargetsScreen), findsOneWidget);
          await tester.tap(find.byType(BackButton));
          await tester.pumpAndSettle();
          expect(find.text('UGX 42.8M'), findsOneWidget);
          await _tapDashboardLink(tester, 'Top customers');
          await tester.pumpAndSettle();
          expect(find.text('1. Greenfield Retailers'), findsOneWidget);
          await tester.tap(find.byType(BackButton));
          await tester.pumpAndSettle();
          expect(
            find.text('Request funds'),
            outlet == 'own' ? findsOneWidget : findsNothing,
          );
          await tester.scrollUntilVisible(find.text('Stock in'), -100);
          await Scrollable.ensureVisible(
            tester.element(find.text('Stock in')),
            alignment: .4,
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Stock in'));
          await tester.pumpAndSettle();
          expect(
            tester
                .widget<OrderListScreen>(find.byType(OrderListScreen))
                .awaitingReceiptOnly,
            isTrue,
          );
          if (outlet == 'own') {
            await tester.tap(find.byType(BackButton));
            await tester.pumpAndSettle();
            await tester.tap(find.byTooltip('Products'));
            await tester.pumpAndSettle();
            final card = tester.widget<ProductCatalogueCard>(
              find.byType(ProductCatalogueCard).first,
            );
            await tester.tap(find.text(card.product.name).first);
            await tester.pumpAndSettle();
            expect(find.byType(ProductDetailsScreen), findsOneWidget);
            expect(find.text('Franchise price'), findsOneWidget);
            await tester.tap(find.text('Add to cart'));
            await tester.pumpAndSettle();
            expect(find.byIcon(Icons.remove_rounded), findsOneWidget);
            Navigator.pop(tester.element(find.byType(ProductDetailsScreen)));
            await tester.pumpAndSettle();
            await tester.tap(find.byTooltip('Dashboard'));
            await tester.pumpAndSettle();
            await _tapDashboardLink(tester, 'Place order');
            await tester.pumpAndSettle();
            expect(find.byType(CreateOrderScreen), findsOneWidget);
            final cash = find.ancestor(
              of: find.text('Cash'),
              matching: find.byType(ChoiceChip),
            );
            final credit = find.ancestor(
              of: find.text('Credit'),
              matching: find.byType(ChoiceChip),
            );
            expect(tester.widget<ChoiceChip>(cash).selected, isFalse);
            expect(
              tester.widget<ChoiceChip>(cash).labelStyle?.color,
              AppColors.textPrimary,
            );
            await tester.tap(cash);
            await tester.pumpAndSettle();
            expect(tester.widget<ChoiceChip>(cash).selected, isTrue);
            expect(
              tester.widget<ChoiceChip>(credit).labelStyle?.color,
              AppColors.textPrimary,
            );
          }
        }
        if (role == UserRole.financeDepartment) {
          await tester.tap(find.text('68%'));
          await tester.pumpAndSettle();
          expect(find.byType(RequestsScreen), findsOneWidget);
          await tester.tap(find.byType(BackButton));
          await tester.pumpAndSettle();
          await _tapDashboardLink(tester, 'Pending EFRIS invoices');
          await tester.pumpAndSettle();
          expect(find.text('EFRIS invoice queue'), findsOneWidget);
          await tester.tap(find.text('ORD-10487'));
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextFormField), 'EFRIS-10487');
          await tester.tap(find.text('Save'));
          await tester.pumpAndSettle();
          expect(find.text('No invoices awaiting a reference'), findsOneWidget);
        }
        if (role == UserRole.systemAdministrator) {
          await tester.tap(find.byTooltip('Open review queue'));
          await tester.pumpAndSettle();
          expect(find.text('Funds & travel approvals'), findsOneWidget);
        }
        final chart = tester
            .widgetList<DashboardChartPair>(find.byType(DashboardChartPair))
            .firstOrNull
            ?.primary;
        final chartDestination = switch (role) {
          UserRole.salesHead => find.byType(TargetsScreen),
          UserRole.fieldAgronomist => find.text('Verified field activity'),
          UserRole.operationsManager => find.text('Weekly stock report'),
          UserRole.warehouse => find.byType(StaffInventoryScreen),
          UserRole.officeSales => find.text('Direct sales history'),
          UserRole.farmmantraStaff => find.text('Open orders'),
          _ => null,
        };
        if (chartDestination != null) {
          await tester.tap(find.byTooltip(chart!.actionLabel));
          await tester.pumpAndSettle();
          expect(chartDestination, findsOneWidget);
          await tester.tap(
            role == UserRole.warehouse
                ? find.byTooltip('Home')
                : find.byType(BackButton),
          );
          await tester.pumpAndSettle();
        }
        final (action, destination) = switch (role) {
          UserRole.salesHead => ('Order reviews', OrderReviewsScreen),
          UserRole.fieldAgronomist => ('Capture visit', FieldZonesScreen),
          UserRole.operationsManager => ('Start count', OutletWork),
          UserRole.officeSales => ('View outlet stock', OutletWork),
          UserRole.farmmantraStaff => ('Franchise stock', StaffInventoryScreen),
          UserRole.warehouse => ('Pack orders', StaffOrderListScreen),
          _ => (null, null),
        };
        if (action != null && destination != null) {
          await _tapDashboardLink(tester, action);
          await tester.pumpAndSettle();
          expect(find.byType(destination), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }, _client),
    );
  }
}

Future<void> _tapDashboardLink(WidgetTester tester, String label) async {
  final link = find.text(label);
  await tester.scrollUntilVisible(
    link,
    160,
    scrollable: find.descendant(
      of: find.byType(DashboardScaffold),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      ),
    ),
  );
  await Scrollable.ensureVisible(tester.element(link), alignment: .4);
  await tester.pumpAndSettle();
  expect(link.hitTestable(), findsOneWidget);
  await tester.tap(link);
}

Future<void> _savePreview(
  WidgetTester tester,
  GlobalKey key,
  String name,
) async {
  final directory = Platform.environment['FARMMANTRA_DASHBOARD_PREVIEWS'];
  if (directory == null) return;
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    try {
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      await File(
        '$directory/$name.png',
      ).writeAsBytes(bytes.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

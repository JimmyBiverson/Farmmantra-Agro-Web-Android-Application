import 'widgets/common/workspace_bottom_bar.dart';
import 'features/operations/presentation/outlet_work.dart';
import 'features/operations/presentation/workspace_ui.dart';
import 'features/operations/presentation/operations_home.dart';
import 'dart:async';
import 'providers/site_settings_provider.dart';
import 'features/operations/presentation/returns_screen.dart';
import 'features/operations/presentation/requests_screen.dart';
import 'screens/admin/admin_shell.dart';
import 'screens/sales_head/sales_head_shell.dart';
import 'screens/agronomist/agronomist_shell.dart';
import 'screens/warehouse/warehouse_shell.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'core/theme/app_theme.dart';
import 'core/enums/user_role.dart';
import 'providers/auth_provider.dart';
import 'screens/splash/splash_screen.dart';
import 'screens/auth/login_screen.dart';
import 'screens/auth/intro_video_screen.dart';
import 'screens/franchise/franchise_shell.dart';
import 'screens/franchise/payments/payment_screen.dart';
import 'screens/staff/staff_shell.dart';
import 'screens/finance/finance_shell.dart';
import 'screens/finance/payments/payment_detail_screen.dart';
import 'screens/franchise/orders/order_detail_screen.dart';
import 'screens/staff/orders/staff_order_detail_screen.dart';
import 'screens/shared/terms/terms_screen.dart';
import 'screens/franchise/statement/statement_screen.dart';
import 'services/notification_service.dart';

class FarmmantraApp extends StatefulWidget {
  const FarmmantraApp({super.key});
  @override
  State<FarmmantraApp> createState() => _FarmmantraAppState();
}

class _FarmmantraAppState extends State<FarmmantraApp>
    with WidgetsBindingObserver {
  GoRouter? _router;
  Timer? _brandingTimer;
  final _pages = WorkspaceRouteObserver();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _brandingTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        _refreshBranding();
      }
    });
  }

  Future<void> _syncCounts() async {
    final user = context.read<AuthProvider>().user;
    if (user?.role != UserRole.operationsManager) return;
    final api = operationsApi(context);
    try {
      await CountOutbox.flush(api, user!.id);
    } catch (_) {
      // The durable queue is retried on resume and while the app is open.
    } finally {
      api.dispose();
    }
  }

  void _refreshBranding() {
    if (mounted) unawaited(_syncCounts());
    if (mounted) context.read<SiteSettingsProvider?>()?.reload();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshBranding();
  }

  String _home(AuthProvider auth) => switch (auth.userRole) {
    UserRole.franchisePartner => '/franchise/dashboard',
    UserRole.financeDepartment => '/finance/dashboard',
    UserRole.systemAdministrator => '/admin/dashboard',
    UserRole.operationsManager ||
    UserRole.officeSales => '/operations/dashboard',
    UserRole.salesHead => '/sales-head/dashboard',
    UserRole.fieldAgronomist => '/agronomist/dashboard',
    UserRole.warehouse => '/warehouse/dashboard',
    _ => '/staff/dashboard',
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = context.read<AuthProvider>();
    _router ??= GoRouter(
      refreshListenable: auth,
      initialLocation: '/',
      redirect: (context, state) {
        final path = state.uri.path;
        const gatePaths = {'/', '/login', '/intro', '/terms'};
        final next = gatePaths.contains(path)
            ? state.uri.queryParameters['next']
            : state.uri.toString();
        String gate(String path) => next == null
            ? path
            : Uri(path: path, queryParameters: {'next': next}).toString();
        if (!auth.isInitialized && !auth.isAuthenticated) {
          return path == '/' ? null : gate('/');
        }
        if (!auth.isAuthenticated) {
          return path == '/login' ? null : gate('/login');
        }
        if (auth.introPending) return path == '/intro' ? null : gate('/intro');
        if (auth.user?.needsTermsAcceptance == true) {
          return path == '/terms' ? null : gate('/terms');
        }
        if (gatePaths.contains(path)) {
          final destination = next == null ? null : Uri.tryParse(next);
          if (destination != null &&
              !destination.hasScheme &&
              !destination.hasAuthority &&
              destination.path.startsWith('/') &&
              !gatePaths.contains(destination.path)) {
            return destination.toString();
          }
          return _home(auth);
        }
        final authorized = path.startsWith('/operations')
            ? true
            : path.startsWith('/admin/')
            ? auth.userRole == UserRole.systemAdministrator
            : path.startsWith('/sales-head/')
            ? auth.userRole == UserRole.salesHead
            : path.startsWith('/agronomist/')
            ? auth.userRole == UserRole.fieldAgronomist
            : path.startsWith('/warehouse/')
            ? auth.userRole == UserRole.warehouse
            : path.startsWith('/franchise/')
            ? auth.userRole == UserRole.franchisePartner
            : path.startsWith('/finance/')
            ? auth.userRole == UserRole.financeDepartment
            : [
                UserRole.systemAdministrator,
                UserRole.farmmantraStaff,
                UserRole.warehouse,
              ].contains(auth.userRole);
        return authorized ? null : _home(auth);
      },
      routes: [
        GoRoute(path: '/', builder: (_, state) => const SplashScreen()),
        GoRoute(path: '/login', builder: (_, state) => const LoginScreen()),
        GoRoute(
          path: '/intro',
          pageBuilder: (_, state) => NoTransitionPage<void>(
            key: state.pageKey,
            child: IntroVideoScreen(onFinished: auth.completeIntro),
          ),
        ),
        GoRoute(path: '/terms', builder: (_, state) => const TermsScreen()),
        ShellRoute(
          navigatorKey: NotificationService.navigatorKey,
          observers: [_pages],
          builder: (context, state, child) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              NotificationService().openPendingNotification();
            });
            return WorkspaceFrame(
              observer: _pages,
              home: _home(auth),
              location: state.uri.path,
              child: child,
            );
          },
          routes: [
            GoRoute(
              path: '/operations/dashboard',
              builder: (_, state) => const OperationsShell(),
            ),
            GoRoute(
              path: '/operations',
              builder: (_, state) => const OperationsHubScreen(),
            ),
            GoRoute(
              path: '/operations/returns',
              builder: (_, state) => const ReturnsScreen(),
            ),
            GoRoute(
              path: '/operations/requests',
              builder: (_, state) => const RequestsScreen(),
            ),
            GoRoute(
              path: '/admin/dashboard',
              builder: (_, state) => const AdminShell(),
            ),
            GoRoute(
              path: '/sales-head/dashboard',
              builder: (_, state) => const SalesHeadShell(),
            ),
            GoRoute(
              path: '/agronomist/dashboard',
              builder: (_, state) => const AgronomistShell(),
            ),
            GoRoute(
              path: '/warehouse/dashboard',
              builder: (_, state) => const WarehouseShell(),
            ),
            GoRoute(
              path: '/franchise/dashboard',
              builder: (_, state) => const FranchiseShell(),
            ),
            GoRoute(
              path: '/staff/dashboard',
              builder: (_, state) => const StaffShell(),
            ),
            GoRoute(
              path: '/finance/dashboard',
              builder: (_, state) => const FinanceShell(),
            ),
            GoRoute(
              path: '/finance/payment-detail',
              builder: (_, state) =>
                  FinancePaymentDetailScreen(paymentId: _id(state)),
            ),
            GoRoute(
              path: '/franchise/order-detail',
              builder: (_, state) => OrderDetailScreen(orderId: _id(state)),
            ),
            GoRoute(
              path: '/franchise/statement',
              builder: (_, state) => const StatementScreen(),
            ),
            GoRoute(
              path: '/franchise/payment',
              builder: (_, state) => const PaymentScreen(),
            ),
            GoRoute(
              path: '/staff/order-detail',
              builder: (_, state) =>
                  StaffOrderDetailScreen(orderId: _id(state)),
            ),
            GoRoute(
              path: '/staff/orders/detail',
              redirect: (_, state) => '/staff/order-detail?id=${_id(state)}',
            ),
          ],
        ),
      ],
      errorBuilder: (_, state) => const Scaffold(
        body: Center(child: Text('This page could not be found.')),
      ),
    );
  }

  String _id(GoRouterState state) =>
      state.extra as String? ?? state.uri.queryParameters['id'] ?? '';

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: context.watch<SiteSettingsProvider?>()?.siteName ?? 'Farmmantra',
    debugShowCheckedModeBanner: false,
    theme: AppTheme.lightTheme,
    routerConfig: _router!,
  );

  @override
  void dispose() {
    _brandingTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _router?.dispose();
    super.dispose();
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/utils/formatters.dart';
import '../../features/operations/data/operations_api.dart';
import '../../features/operations/presentation/field_reports_screen.dart';
import '../../features/operations/presentation/requests_screen.dart';
import '../../features/operations/presentation/returns_screen.dart';
import '../../features/operations/presentation/reviews_targets_screen.dart';
import '../../features/operations/presentation/workspace_ui.dart';
import '../../providers/auth_provider.dart';
import '../../providers/inventory_provider.dart';
import '../../widgets/common/dashboard_donut.dart';
import '../../widgets/common/dashboard_ui.dart';
import 'franchise_shell.dart';
import 'orders/create_order_screen.dart';
import 'orders/order_list_screen.dart';
import 'payments/payment_screen.dart';
import 'sales/create_sale_screen.dart';

class FranchiseDashboard extends StatefulWidget {
  const FranchiseDashboard({super.key});

  @override
  State<FranchiseDashboard> createState() => _FranchiseDashboardState();
}

class _FranchiseDashboardState extends State<FranchiseDashboard> {
  late final OperationsApi _api;
  Map<String, dynamic>? _summary;
  String? _error;
  Timer? _timer;
  Future<void>? _refresh;

  @override
  void initState() {
    super.initState();
    _api = operationsApi(context);
    unawaited(_loadSummary());
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          ModalRoute.of(context)?.isCurrent == true) {
        unawaited(_loadSummary());
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _api.dispose();
    super.dispose();
  }

  Future<void> _loadSummary() => _refresh ??= _fetchSummary().whenComplete(() {
    _refresh = null;
  });

  Future<void> _fetchSummary() async {
    try {
      final response = await _api.get('operations/dashboard');
      final summary = Map<String, dynamic>.from(response['data'] as Map);
      if (mounted) {
        setState(() {
          _summary = summary;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = operationError(error));
    }
  }

  Future<void> _reload() async {
    await Future.wait<void>([
      _loadSummary(),
      context.read<InventoryProvider>().loadInventory(),
    ]);
  }

  Future<void> _openAndRefresh(Widget screen) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => screen));
    if (mounted) await _reload();
  }

  String _money(Object? amount) =>
      amount == null ? '—' : Formatters.currency(amount);

  double? _achievement(String period) {
    final achievements = _summary?['achievements'];
    final target = achievements is Map ? achievements[period] : null;
    final percent = target is Map ? target['percentage'] : null;
    return percent == null ? null : Formatters.toNum(percent).toDouble() / 100;
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final inventory = context.watch<InventoryProvider>();
    final alerts = [...inventory.outOfStockItems, ...inventory.lowStockItems];
    final overdue = Formatters.toNum(_summary?['overdue_amount']);
    final oldestDays = _summary?['oldest_outstanding_days'];
    final month = _achievement('monthly');
    void payments() => _openAndRefresh(const PaymentScreen());
    void statement() => context.push('/franchise/statement');
    void stock() => FranchiseTabScope.of(context)?.onSwitchTab(3);
    void targets() => openWorkspace(context, const TargetsScreen());

    return DashboardScaffold(
      onRefresh: _reload,
      children: [
        DashboardGreeting(
          role: switch (user?.outletType) {
            'own' => 'Own Outlet',
            'appointed' => 'Appointed Franchise',
            _ => 'Franchise Dashboard',
          },
          name: user?.name,
          subtitle: user?.franchiseName,
        ),
        if (_summary == null && _error == null)
          const LinearProgressIndicator(semanticsLabel: 'Loading dashboard'),
        if (_error != null)
          DashboardLink(
            icon: Icons.refresh,
            title: 'Refresh dashboard',
            subtitle: _summary == null
                ? _error
                : 'Showing the last loaded figures.',
            onTap: _reload,
          ),
        DashboardDonut(
          title: 'Monthly sales target',
          value: month == null ? '—' : '${(month * 100).round()}%',
          actionLabel: 'View targets',
          onTap: targets,
          showLegend: false,
          segments: dashboardRatioSlices(
            month,
            filled: 'Achieved',
            remaining: 'Remaining',
          ),
        ),
        DashboardPanel(
          onTap: targets,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Expanded(
                child: DashboardProgress('Week', _achievement('weekly')),
              ),
              Expanded(child: DashboardProgress('YTD', _achievement('yearly'))),
            ],
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Expanded(
              child: DashboardPanel(
                color: dashboardLime,
                onTap: stock,
                child: DashboardMetric(
                  'Stock value',
                  Formatters.compactCurrency(
                    _summary?['stock_value'] ??
                        (inventory.items.isEmpty ? null : inventory.totalValue),
                  ),
                ),
              ),
            ),
            Expanded(
              child: DashboardPanel(
                color: dashboardAmber,
                onTap: statement,
                child: DashboardMetric(
                  'Outstanding',
                  Formatters.compactCurrency(_summary?['outstanding']),
                  subtitle: oldestDays == null
                      ? null
                      : 'Oldest balance · $oldestDays days',
                ),
              ),
            ),
          ],
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Expanded(
              child: DashboardPanel(
                color: const Color(0xffe6f2f8),
                onTap: payments,
                child: DashboardMetric(
                  'Paid today',
                  Formatters.compactCurrency(_summary?['payments_today']),
                ),
              ),
            ),
            Expanded(
              child: DashboardPanel(
                color: const Color(0xffefeafa),
                onTap: payments,
                child: DashboardMetric(
                  'Paid this month',
                  Formatters.compactCurrency(_summary?['payments_month']),
                ),
              ),
            ),
          ],
        ),
        if (overdue > 0)
          DashboardLink(
            icon: Icons.warning_amber_rounded,
            title: 'Payment overdue',
            value: _money(overdue),
            urgent: true,
            onTap: statement,
          ),
        if (alerts.isNotEmpty)
          DashboardLink(
            icon: Icons.inventory_2_outlined,
            title: 'Stock alerts',
            subtitle:
                '${inventory.lowStockItems.length} low stock · ${inventory.outOfStockItems.length} out of stock',
            urgent: true,
            onTap: () => _openList('Stock alerts', [
              for (final item in alerts)
                DashboardPanel(
                  child: DashboardMetric(
                    item.productName,
                    item.isOutOfStock
                        ? 'Out of stock'
                        : '${Formatters.quantity(item.quantity)} in stock',
                  ),
                ),
            ]),
          ),
        const DashboardHeading('Quick actions'),
        DashboardActions(
          actions: [
            DashboardAction(
              Icons.receipt_long_outlined,
              'Post expense',
              () => openWorkspace(
                context,
                const RequestFormScreen(initialType: 'expense'),
              ),
            ),
            DashboardAction(
              Icons.move_to_inbox_outlined,
              'Stock in',
              () => _openAndRefresh(
                const WorkspacePage(
                  title: 'Receive stock',
                  child: OrderListScreen(awaitingReceiptOnly: true),
                ),
              ),
            ),
            DashboardAction(
              Icons.point_of_sale_outlined,
              'Stock out',
              () => _openAndRefresh(const CreateSaleScreen()),
            ),
            if (user?.outletType == 'own')
              DashboardAction(
                Icons.account_balance_wallet_outlined,
                'Request funds',
                () => openWorkspace(
                  context,
                  const RequestFormScreen(initialType: 'funds'),
                ),
              ),
            DashboardAction(Icons.payments_outlined, 'Post payment', payments),
            DashboardAction(
              Icons.add_shopping_cart,
              'Place order',
              () => openWorkspace(context, const CreateOrderScreen()),
            ),
          ],
        ),
        DashboardLink(
          icon: Icons.people_outline,
          title: 'Top 10 customers',
          onTap: _showCustomers,
        ),
        DashboardPanel(
          onTap: statement,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Expanded(
                child: DashboardMetric(
                  'Monthly margin',
                  Formatters.compactCurrency(_summary?['monthly_margin']),
                ),
              ),
              Expanded(
                child: DashboardMetric(
                  'Monthly sales',
                  Formatters.compactCurrency(_summary?['monthly_sales']),
                ),
              ),
            ],
          ),
        ),
        DashboardLink(
          icon: Icons.assignment_return_outlined,
          title: 'Goods returns',
          onTap: () => openWorkspace(context, const ReturnsScreen()),
        ),
        DashboardLink(
          icon: Icons.inventory_outlined,
          title: 'Weekly stock report',
          onTap: () => openWorkspace(
            context,
            const ExportReportsScreen(franchiseOnly: true),
          ),
        ),
      ],
    );
  }

  void _openList(String title, List<Widget> children) {
    openWorkspace(
      context,
      WorkspacePage(
        title: title,
        child: DashboardScaffold(children: children),
      ),
    );
  }

  void _showCustomers() {
    final customers =
        (_summary?['top_customers'] as List?)?.whereType<Map>().toList() ??
        const <Map>[];
    _openList('Top 10 customers', [
      if (customers.isEmpty)
        WorkspaceEmpty(
          title: _summary == null
              ? 'Sales data unavailable'
              : 'No customer sales yet',
          message: _summary == null
              ? 'Return to the dashboard and refresh.'
              : 'Customers will appear here once you record sales.',
          icon: Icons.people_outline,
        ),
      for (final (index, customer) in customers.indexed)
        DashboardPanel(
          child: DashboardMetric(
            '${index + 1}. ${customer['name'] ?? 'Customer'}',
            _money(customer['total']),
          ),
        ),
    ]);
  }
}

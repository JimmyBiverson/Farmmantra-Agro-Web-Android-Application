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
import '../../models/inventory.dart';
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
  final _productSearch = TextEditingController();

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
    _productSearch.dispose();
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
    final availableCredit = _summary?['available_credit'];
    final committedCredit = _summary?['committed_credit'];
    final month = _achievement('monthly');
    final paymentToday = _summary?['payments_today'];
    final paymentMonth = _summary?['payments_month'];
    final stockRevision = [
      for (final item in alerts)
        '${item.id}:${item.quantity}:${item.reorderLevel}:${item.lastUpdated}',
    ]..sort();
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
        TextField(
          controller: _productSearch,
          textInputAction: TextInputAction.search,
          onSubmitted: (value) => openWorkspace(
            context,
            CreateOrderScreen(initialSearch: value.trim()),
          ),
          decoration: InputDecoration(
            labelText: 'Search by trade name or SKU',
            suffixIcon: IconButton(
              icon: const Icon(Icons.search),
              tooltip: 'Search products',
              onPressed: () => openWorkspace(
                context,
                CreateOrderScreen(initialSearch: _productSearch.text.trim()),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: () => openWorkspace(context, const CreateOrderScreen()),
          icon: const Icon(Icons.add),
          label: const Text('Add new order'),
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
        DashboardChartPair(
          primary: DashboardDonut(
            title: 'Monthly sales target',
            value: _percent(month),
            actionLabel: 'View targets',
            onTap: targets,
            showLegend: false,
            segments: dashboardRatioSlices(
              month,
              filled: 'Achieved',
              remaining: 'Remaining',
            ),
            footer: Text(
              'Week ${_percent(_achievement('weekly'))} · YTD ${_percent(_achievement('yearly'))}',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ),
          secondary: DashboardDonut(
            title: 'Payments this month',
            value: Formatters.compactCurrency(paymentMonth),
            actionLabel: 'View payments',
            onTap: payments,
            segments: dashboardPaymentSlices(paymentToday, paymentMonth),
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
                  icon: Icons.inventory_2_outlined,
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
                  icon: Icons.paid_outlined,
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
                  icon: Icons.account_balance_wallet_outlined,
                ),
              ),
            ),
            Expanded(
              child: DashboardPanel(
                color: dashboardLime,
                onTap: payments,
                child: DashboardMetric(
                  'Paid this month',
                  Formatters.compactCurrency(_summary?['payments_month']),
                  icon: Icons.calendar_month_outlined,
                ),
              ),
            ),
          ],
        ),
        if (availableCredit != null)
          DashboardLink(
            icon: Icons.credit_score_outlined,
            title: 'Available credit',
            value: _money(availableCredit),
            subtitle: 'Open credit orders · ${_money(committedCredit)}',
            onTap: statement,
          ),
        if (overdue > 0)
          DashboardLink(
            icon: Icons.warning_amber_rounded,
            title: 'Payment overdue',
            value: _money(overdue),
            urgent: true,
            alertId: 'franchise-payment-overdue',
            alertVersion: '$overdue:$oldestDays',
            onTap: statement,
          ),
        if (alerts.isNotEmpty)
          DashboardLink(
            icon: Icons.inventory_2_outlined,
            title: inventory.outOfStockItems.isEmpty
                ? '${alerts.length} low-stock items'
                : 'Stock alerts · ${alerts.length}',
            subtitle:
                '${inventory.lowStockItems.length} low stock · ${inventory.outOfStockItems.length} out of stock',
            urgent: true,
            alertId: 'franchise-stock-alerts',
            alertVersion: stockRevision.join('|'),
            onTap: () =>
                openWorkspace(context, _StockAlertDetails(items: alerts)),
          ),
        const DashboardHeading('Quick actions'),
        DashboardActions(
          actions: [
            DashboardAction(
              Icons.receipt_long_outlined,
              'Expense',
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
            if (user?.outletType != 'own')
              DashboardAction(
                Icons.payments_outlined,
                'Post payment',
                payments,
              ),
            DashboardAction(
              Icons.people_outline,
              'Top customers',
              _showCustomers,
            ),
            DashboardAction(
              Icons.add_shopping_cart,
              'Place order',
              () => openWorkspace(context, const CreateOrderScreen()),
            ),
          ],
        ),
        if (user?.outletType == 'own')
          DashboardLink(
            icon: Icons.payments_outlined,
            title: 'Post payment',
            onTap: payments,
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

  String _percent(double? fraction) =>
      fraction == null ? '—' : '${(fraction * 100).round()}%';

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

class _StockAlertDetails extends StatefulWidget {
  const _StockAlertDetails({required this.items});

  final List<InventoryItem> items;

  @override
  State<_StockAlertDetails> createState() => _StockAlertDetailsState();
}

class _StockAlertDetailsState extends State<_StockAlertDetails> {
  String _sort = 'Stock level';

  @override
  Widget build(BuildContext context) {
    final items = [...widget.items]
      ..sort((a, b) {
        final comparison = switch (_sort) {
          'Newest' => '${b.lastUpdated}'.compareTo('${a.lastUpdated}'),
          'Product' => a.productName.toLowerCase().compareTo(
            b.productName.toLowerCase(),
          ),
          _ => a.quantity.compareTo(b.quantity),
        };
        return comparison == 0 ? a.id.compareTo(b.id) : comparison;
      });
    return WorkspacePage(
      title: 'Stock alerts',
      child: DashboardScaffold(
        children: [
          DashboardSortStrip(
            options: const ['Newest', 'Stock level', 'Product'],
            selected: _sort,
            onSelected: (value) => setState(() => _sort = value),
          ),
          for (final item in items)
            DashboardPanel(
              child: DashboardMetric(
                item.productName,
                item.isOutOfStock
                    ? 'Out of stock'
                    : '${Formatters.quantity(item.quantity)} in stock',
              ),
            ),
        ],
      ),
    );
  }
}

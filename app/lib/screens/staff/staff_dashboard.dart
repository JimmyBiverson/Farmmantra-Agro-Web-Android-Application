import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/enums/app_enums.dart';
import '../../core/utils/formatters.dart';
import '../../features/operations/presentation/workspace_ui.dart';
import '../../models/order.dart';
import '../../providers/auth_provider.dart';
import '../../providers/order_provider.dart';
import '../../widgets/common/dashboard_ui.dart';
import '../../widgets/common/dashboard_donut.dart';
import 'inventory/staff_inventory_screen.dart';
import 'orders/staff_order_list_screen.dart';
import 'staff_shell.dart';

class StaffDashboard extends StatefulWidget {
  const StaffDashboard({super.key});

  @override
  State<StaffDashboard> createState() => _StaffDashboardState();
}

class _StaffDashboardState extends State<StaffDashboard> {
  bool _loading = true;
  Future<void>? _pending;
  String _sort = 'Newest';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refresh();
    });
  }

  Future<void> _refresh() =>
      _pending ??= _load().whenComplete(() => _pending = null);

  Future<void> _load() async {
    final provider = context.read<OrderProvider>();
    await Future.wait([provider.loadOrders(), provider.loadStaffDashboard()]);
    if (mounted) setState(() => _loading = false);
  }

  void _showOrders([OrderStatus? status]) {
    final tabs = StaffTabScope.of(context);
    if (tabs != null) {
      tabs.onSwitchToOrders(status);
    } else {
      openWorkspace(context, StaffOrderListScreen(initialFilter: status));
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final provider = context.watch<OrderProvider>();
    final data = provider.staffDashboard;
    final summary = data['summary'] is Map ? data['summary'] as Map : const {};
    final counts = data['open_order_counts'] is Map
        ? data['open_order_counts'] as Map
        : const {};
    final orders = provider.orders;
    final pending = counts['awaiting_review'] ?? summary['pending_orders'];
    final inProgress = counts['in_progress'];
    final dispatched = counts['dispatched'];
    final open = counts['total'];
    final overdue = summary['overdue_dispatch_orders'];
    final lowStock = summary['low_stock_products'];
    final onTrack = open == null || overdue == null
        ? null
        : (Formatters.toInt(open) - Formatters.toInt(overdue)).clamp(
            0,
            Formatters.toInt(open),
          );
    final stockRows = data['warehouse_stock'];
    final lowStockRevision = [
      if (stockRows is List)
        for (final item in stockRows.whereType<Map>().where(
          (item) => item['is_low'] == true,
        ))
          '${item['sku']}:${item['quantity']}:${item['reorder_level']}',
    ]..sort();
    final recent = ([...orders]..sort(_compareOrders)).take(3);
    void showOverdue() => _showFollowUps(
      title: 'Overdue orders',
      emptyMessage: 'No orders are past the dispatch target.',
      path: 'staff/orders?overdue=1',
    );
    void showLowStock() =>
        openWorkspace(context, const StaffInventoryScreen(lowStockOnly: true));
    void showFranchiseStock() =>
        openWorkspace(context, const StaffInventoryScreen(initialTab: 1));
    return DashboardScaffold(
      onRefresh: _refresh,
      children: [
        DashboardGreeting(role: 'Farmmantra Staff', name: user?.name),
        if (_loading && data.isEmpty) const LinearProgressIndicator(),
        if (!_loading && provider.error != null)
          DashboardLink(
            icon: Icons.refresh,
            title: 'Refresh dashboard',
            subtitle: provider.error,
            onTap: _refresh,
          ),
        DashboardChartPair(
          primary: DashboardDonut(
            title: 'Open orders',
            value: _display(open),
            actionLabel: 'View orders',
            onTap: () => _showFollowUps(
              title: 'Open orders',
              emptyMessage: 'No orders are currently open.',
              path: 'staff/orders?open=1',
            ),
            segments: [
              DashboardSlice(
                label: 'Awaiting review',
                amount: Formatters.toDouble(pending),
                displayValue: _display(pending),
                color: dashboardChartGold,
                onTap: () => _showFollowUps(
                  title: 'Orders awaiting review',
                  emptyMessage: 'No orders are awaiting review.',
                  path: 'staff/orders?open=1&status=pending',
                ),
              ),
              DashboardSlice(
                label: 'In progress',
                amount: Formatters.toDouble(inProgress),
                displayValue: _display(inProgress),
                color: dashboardChartBlue,
                onTap: () => _showFollowUps(
                  title: 'Orders in progress',
                  emptyMessage: 'No orders are in progress.',
                  path: 'staff/orders?in_progress=1',
                ),
              ),
              DashboardSlice(
                label: 'Dispatched',
                amount: Formatters.toDouble(dispatched),
                displayValue: _display(dispatched),
                color: dashboardChartGreen,
                onTap: () => _showFollowUps(
                  title: 'Dispatched orders',
                  emptyMessage: 'No orders are out for delivery.',
                  path: 'staff/orders?open=1&delivery_status=out_for_delivery',
                ),
              ),
            ],
          ),
          secondary: DashboardDonut(
            title: 'Dispatch follow-ups',
            value: _display(overdue),
            actionLabel: 'View overdue orders',
            onTap: showOverdue,
            segments: [
              DashboardSlice(
                label: 'On track',
                amount: Formatters.toDouble(onTrack),
                displayValue: _display(onTrack),
                color: dashboardChartGreen,
              ),
              DashboardSlice(
                label: 'Overdue',
                amount: Formatters.toDouble(overdue),
                displayValue: _display(overdue),
                color: dashboardChartGold,
              ),
            ],
          ),
        ),
        Row(
          spacing: 8,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: DashboardLink(
                icon: Icons.schedule_outlined,
                title: 'Overdue orders',
                value: _display(overdue),
                urgent: Formatters.toInt(overdue) > 0,
                alertId: 'staff-dispatch-overdue',
                onTap: showOverdue,
              ),
            ),
            Expanded(
              child: DashboardLink(
                icon: Icons.warning_amber_outlined,
                title: 'Low-stock alerts',
                value: _display(lowStock),
                urgent: Formatters.toInt(lowStock) > 0,
                alertId: 'staff-low-stock',
                alertVersion: '$lowStock/${lowStockRevision.join('|')}',
                onTap: showLowStock,
              ),
            ),
          ],
        ),
        DashboardLink(
          icon: Icons.inventory_2_outlined,
          title: 'Franchise stock',
          subtitle: 'Weekly report',
          onTap: showFranchiseStock,
        ),
        Row(
          children: [
            const Expanded(child: DashboardHeading('Recent activity')),
            TextButton(onPressed: _showOrders, child: const Text('View all')),
          ],
        ),
        DashboardSortStrip(
          options: const ['Newest', 'Order status', 'Due date'],
          selected: _sort,
          onSelected: (value) => setState(() => _sort = value),
        ),
        if (recent.isEmpty && !_loading)
          const DashboardPanel(child: Text('Recent orders will appear here.')),
        for (final order in recent)
          DashboardLink(
            icon: Icons.receipt_long_outlined,
            title: order.displayOrderNumber,
            subtitle: [
              if (order.franchiseName.isNotEmpty) order.franchiseName,
              if (order.items.isNotEmpty &&
                  order.items.first.productName.isNotEmpty)
                order.items.first.productName,
              _status(order),
            ].join(' · '),
            value: Formatters.currency(order.totalAmount),
            onTap: () => context.push('/staff/order-detail', extra: order.id),
          ),
      ],
    );
  }

  int _compareOrders(Order a, Order b) {
    final latest = (b.createdAt?.millisecondsSinceEpoch ?? 0).compareTo(
      a.createdAt?.millisecondsSinceEpoch ?? 0,
    );
    final comparison = switch (_sort) {
      'Order status' => _status(a).compareTo(_status(b)),
      'Due date' =>
        (a.expectedDeliveryDate?.millisecondsSinceEpoch ?? 0x7fffffffffffffff)
            .compareTo(
              b.expectedDeliveryDate?.millisecondsSinceEpoch ??
                  0x7fffffffffffffff,
            ),
      _ => latest,
    };
    return comparison == 0 ? latest : comparison;
  }

  String _status(Order order) => order.isOutForDelivery
      ? 'Dispatched'
      : order.statusEnum == OrderStatus.pending
      ? 'Awaiting review'
      : order.statusEnum == OrderStatus.approved
      ? 'In progress'
      : order.statusEnum.displayName;

  String _display(Object? value) =>
      value == null ? '—' : Formatters.quantity(value);

  void _showFollowUps({
    required String title,
    required String emptyMessage,
    required String path,
  }) {
    openWorkspace(
      context,
      WorkspacePage(
        title: title,
        child: RemoteRecords(
          path: path,
          emptyMessage: emptyMessage,
          builder: (context, order, _) => _orderRecord(context, order),
        ),
      ),
    );
  }

  Widget _orderRecord(BuildContext context, Map<String, dynamic> order) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: DashboardLink(
          icon: Icons.receipt_long_outlined,
          title: order['order_number']?.toString() ?? order['id'].toString(),
          subtitle: order['franchise']?['name']?.toString(),
          value: Formatters.currency(order['total_amount']),
          onTap: () => context.push(
            '/staff/order-detail',
            extra: order['id'].toString(),
          ),
        ),
      );
}

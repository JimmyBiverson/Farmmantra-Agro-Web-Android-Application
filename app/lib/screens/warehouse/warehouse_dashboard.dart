import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/enums/app_enums.dart';
import '../../core/refresh/auto_refresh_mixin.dart';
import '../../core/utils/formatters.dart';
import '../../features/operations/data/operations_api.dart';
import '../../features/operations/presentation/requests_screen.dart';
import '../../features/operations/presentation/returns_screen.dart';
import '../../features/operations/presentation/workspace_ui.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/common/dashboard_donut.dart';
import '../../widgets/common/dashboard_ui.dart';
import '../staff/orders/staff_order_list_screen.dart';
import 'warehouse_receiving_screen.dart';

class WarehouseDashboard extends StatefulWidget {
  const WarehouseDashboard({super.key, required this.onInventory});

  final VoidCallback onInventory;

  @override
  State<WarehouseDashboard> createState() => _WarehouseDashboardState();
}

class _WarehouseDashboardState extends State<WarehouseDashboard>
    with AutoRefreshMixin<WarehouseDashboard> {
  late final OperationsApi _api;
  Map<String, dynamic>? _summary;
  String? _error;
  Future<void>? _pending;
  String _sort = 'Expiry';

  @override
  void initState() {
    super.initState();
    _api = operationsApi(context);
    unawaited(_refresh());
    startAutoRefresh();
  }

  @override
  Set<BusinessDataArea> get autoRefreshAreas => const {
    BusinessDataArea.stock,
    BusinessDataArea.orders,
  };

  @override
  void onAutoRefresh() {
    if (ModalRoute.of(context)?.isCurrent == true) unawaited(_refresh());
  }

  @override
  void dispose() {
    _api.dispose();
    super.dispose();
  }

  Future<void> _refresh() => _pending ??= _load().whenComplete(() {
    _pending = null;
  });

  Future<void> _load() async {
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

  String _quantity(String key) =>
      _summary?[key] == null ? '—' : Formatters.quantity(_summary?[key]);

  Future<void> _open(Widget child) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => child));
    if (mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final name = context.watch<AuthProvider>().user?.name;
    final batches =
        (_summary?['expiring_batches'] as List?)?.whereType<Map>().toList() ??
        <Map>[];
    batches.sort((a, b) => _compareBatches(a, b, 'expires_at'));
    final initialBatch = batches.firstOrNull;
    final urgentBatch =
        initialBatch != null && (_expiryDays(initialBatch) ?? 91) <= 30
        ? initialBatch
        : null;
    if (_sort != 'Expiry') {
      final key = _sort == 'Batch' ? 'batch' : 'sku';
      batches.sort((a, b) => _compareBatches(a, b, key));
    }
    void receive() => _open(const ReturnsScreen());
    void dispatch() =>
        _open(const StaffOrderListScreen(readyToDispatchOnly: true));
    void review() =>
        _open(const StaffOrderListScreen(initialFilter: OrderStatus.pending));
    final stockIn = Formatters.toDouble(_summary?['stock_in_today']);
    final stockOut = Formatters.toDouble(_summary?['stock_out_today']);
    final ready = Formatters.toDouble(_summary?['ready_to_dispatch']);
    final pending = Formatters.toDouble(_summary?['pending_order_reviews']);
    final dispatchCount = _quantity('ready_to_dispatch');
    final pendingCount = _quantity('pending_order_reviews');
    void queue() => _open(
      WorkspacePage(
        title: 'Warehouse queue',
        child: DashboardScaffold(
          children: [
            DashboardLink(
              icon: Icons.local_shipping_outlined,
              title: 'Dispatch queue',
              value: dispatchCount,
              onTap: dispatch,
            ),
            DashboardLink(
              icon: Icons.fact_check_outlined,
              title: 'Orders to review',
              value: pendingCount,
              onTap: review,
            ),
          ],
        ),
      ),
    );

    return DashboardScaffold(
      onRefresh: _refresh,
      children: [
        DashboardGreeting(role: 'Warehouse', name: name),
        if (_summary == null && _error == null)
          const LinearProgressIndicator(semanticsLabel: 'Loading dashboard'),
        if (_error != null)
          DashboardLink(
            icon: Icons.refresh,
            title: 'Refresh dashboard',
            subtitle: _error,
            onTap: _refresh,
          ),
        DashboardChartPair(
          primary: DashboardDonut(
            title: 'Stock movement',
            value: _summary == null
                ? '—'
                : '${Formatters.quantity(stockIn + stockOut)} pcs',
            actionLabel: 'View stock',
            onTap: widget.onInventory,
            segments: [
              DashboardSlice(
                label: 'In',
                amount: stockIn,
                displayValue: _quantity('stock_in_today'),
                color: dashboardChartGreen,
              ),
              DashboardSlice(
                label: 'Out',
                amount: stockOut,
                displayValue: _quantity('stock_out_today'),
                color: dashboardChartGold,
              ),
            ],
          ),
          secondary: DashboardDonut(
            title: 'Warehouse queue',
            value: _summary == null
                ? '—'
                : '${Formatters.quantity(ready + pending)} orders',
            actionLabel: 'View queue',
            onTap: queue,
            segments: [
              DashboardSlice(
                label: 'Ready',
                amount: ready,
                displayValue: dispatchCount,
                color: const Color(0xff54cb7d),
                onTap: dispatch,
              ),
              DashboardSlice(
                label: 'Review',
                amount: pending,
                displayValue: pendingCount,
                color: const Color(0xff7f87ed),
                onTap: review,
              ),
            ],
          ),
        ),
        if (urgentBatch != null)
          DashboardLink(
            icon: Icons.warning_amber_outlined,
            title:
                '${_batchName(urgentBatch)} ${(_expiryDays(urgentBatch) ?? 0) < 0 ? 'expired' : 'expires soon'}',
            urgent: true,
            alertId:
                'warehouse-batch-${urgentBatch['sku']}-${urgentBatch['batch']}-${urgentBatch['expires_at']}',
            onTap: widget.onInventory,
          ),
        DashboardPanel(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
          child: Column(
            children: [
              ListTile(
                dense: true,
                minTileHeight: 44,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.local_shipping_outlined,
                  color: dashboardForest,
                ),
                title: const Text('Dispatch queue'),
                trailing: _WarehouseCount(dispatchCount),
                onTap: dispatch,
              ),
              const Divider(height: 1),
              ListTile(
                dense: true,
                minTileHeight: 44,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.assignment_return_outlined,
                  color: dashboardForest,
                ),
                title: const Text('Incoming returns'),
                trailing: _WarehouseCount(
                  _quantity('incoming_returns'),
                  color: dashboardAmber,
                ),
                onTap: receive,
              ),
            ],
          ),
        ),
        if (batches.isEmpty)
          DashboardPanel(
            onTap: widget.onInventory,
            child: Text(
              _summary == null
                  ? 'Expiry data unavailable.'
                  : 'No stocked batches expire within 90 days.',
            ),
          ),
        for (final batch in batches)
          DashboardLink(
            icon: Icons.inventory_2_outlined,
            title: _batchName(batch),
            subtitle: batch['sku']?.toString(),
            value: _expiryLabel(batch),
            onTap: widget.onInventory,
          ),
        const DashboardHeading('Quick actions'),
        DashboardActions(
          actions: [
            DashboardAction(
              Icons.move_to_inbox_outlined,
              'Receive stock',
              () => _open(
                const WorkspacePage(
                  title: 'Stock In',
                  child: WarehouseReceivingScreen(),
                ),
              ),
            ),
            DashboardAction(
              Icons.receipt_long_outlined,
              'Receipt history',
              () => _open(
                const WorkspacePage(
                  title: 'Warehouse receipts',
                  child: WarehouseReceiptHistory(),
                ),
              ),
            ),
            DashboardAction(
              Icons.inventory_2_outlined,
              'Pack orders',
              dispatch,
            ),
            DashboardAction(
              Icons.account_balance_wallet_outlined,
              'Request funds',
              () => _open(const RequestFormScreen(initialType: 'funds')),
            ),
          ],
        ),
        DashboardSortStrip(
          options: const ['Expiry', 'Product', 'Batch'],
          selected: _sort,
          onSelected: (value) => setState(() => _sort = value),
        ),
      ],
    );
  }

  static int _compareBatches(Map a, Map b, String field) =>
      (a[field]?.toString().toLowerCase() ?? '').compareTo(
        b[field]?.toString().toLowerCase() ?? '',
      );

  static int? _expiryDays(Map batch) {
    final expires = DateTime.tryParse(batch['expires_at']?.toString() ?? '');
    if (expires == null) return null;
    final now = DateTime.now();
    return DateTime.utc(
      expires.year,
      expires.month,
      expires.day,
    ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  }

  static String _batchName(Map batch) =>
      batch['batch']?.toString().isNotEmpty == true
      ? "Batch ${batch['batch']}"
      : batch['sku']?.toString() ?? 'Warehouse batch';

  static String _expiryLabel(Map batch) => switch (_expiryDays(batch)) {
    null => 'Expiry unknown',
    < 0 => 'Expired',
    0 => 'Expires today',
    1 => 'Expires in 1 day',
    final days => 'Expires in $days days',
  };
}

class _WarehouseCount extends StatelessWidget {
  const _WarehouseCount(this.count, {this.color = dashboardLime});

  final String count;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 8,
    children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(count, style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
      const Icon(Icons.chevron_right, size: 18),
    ],
  );
}

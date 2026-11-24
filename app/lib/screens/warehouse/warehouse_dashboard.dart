import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/utils/formatters.dart';
import '../../features/operations/data/operations_api.dart';
import '../../features/operations/presentation/requests_screen.dart';
import '../../features/operations/presentation/returns_screen.dart';
import '../../features/operations/presentation/reviews_targets_screen.dart';
import '../../features/operations/presentation/workspace_ui.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/common/dashboard_donut.dart';
import '../../widgets/common/dashboard_ui.dart';
import '../staff/orders/staff_order_list_screen.dart';

class WarehouseDashboard extends StatefulWidget {
  const WarehouseDashboard({super.key, required this.onInventory});

  final VoidCallback onInventory;

  @override
  State<WarehouseDashboard> createState() => _WarehouseDashboardState();
}

class _WarehouseDashboardState extends State<WarehouseDashboard> {
  late final OperationsApi _api;
  Map<String, dynamic>? _summary;
  String? _error;
  Future<void>? _pending;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _api = operationsApi(context);
    unawaited(_refresh());
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          ModalRoute.of(context)?.isCurrent == true) {
        unawaited(_refresh());
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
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
        (_summary?['expiring_batches'] as List?)?.whereType<Map>() ??
        const <Map>[];
    void receive() => _open(const ReturnsScreen());
    void dispatch() =>
        _open(const StaffOrderListScreen(readyToDispatchOnly: true));
    final stockIn = Formatters.toDouble(_summary?['stock_in_today']);
    final stockOut = Formatters.toDouble(_summary?['stock_out_today']);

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
        DashboardDonut(
          title: 'Today’s stock movement',
          value: _summary == null
              ? '—'
              : '${Formatters.quantity(stockIn + stockOut)} pcs',
          actionLabel: 'View stock',
          legendBeside: true,
          onTap: widget.onInventory,
          segments: [
            DashboardSlice(
              label: 'Stock in',
              amount: stockIn,
              displayValue: '${_quantity('stock_in_today')} pcs',
              color: dashboardChartGreen,
            ),
            DashboardSlice(
              label: 'Stock out',
              amount: stockOut,
              displayValue: '${_quantity('stock_out_today')} pcs',
              color: dashboardChartBlue,
            ),
          ],
        ),
        DashboardPanel(
          onTap: widget.onInventory,
          color: batches.isEmpty ? null : dashboardAmber,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              const DashboardHeading('Batch & expiry'),
              if (batches.isEmpty)
                Text(
                  _summary == null
                      ? 'Expiry data unavailable.'
                      : 'No stocked batches expire within 90 days.',
                ),
              for (final batch in batches)
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: Text(
                        '${batch['sku'] ?? 'Product'}\nBatch ${batch['batch'] ?? '—'}',
                      ),
                    ),
                    Flexible(
                      child: Text(
                        Formatters.date(batch['expires_at']),
                        textAlign: TextAlign.end,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
        DashboardLink(
          icon: Icons.local_shipping_outlined,
          title: 'Dispatch queue',
          value: '${_quantity('ready_to_dispatch')} ready',
          onTap: dispatch,
        ),
        DashboardLink(
          icon: Icons.assignment_return_outlined,
          title: 'Incoming goods returns',
          value: _quantity('incoming_returns'),
          urgent: Formatters.toNum(_summary?['incoming_returns']) > 0,
          onTap: receive,
        ),
        DashboardActions(
          actions: [
            DashboardAction(
              Icons.move_to_inbox_outlined,
              'Receive stock',
              widget.onInventory,
            ),
            DashboardAction(Icons.inventory_2_outlined, 'Pack order', dispatch),
            DashboardAction(
              Icons.account_balance_wallet_outlined,
              'Request funds',
              () => _open(const RequestFormScreen(initialType: 'funds')),
            ),
          ],
        ),
        DashboardLink(
          icon: Icons.fact_check_outlined,
          title: 'Orders to review',
          value: _quantity('pending_order_reviews'),
          onTap: () => _open(const OrderReviewsScreen()),
        ),
        DashboardLink(
          icon: Icons.account_balance_wallet_outlined,
          title: 'Warehouse funds',
          onTap: () => _open(const RequestsScreen(initialType: 'funds')),
        ),
      ],
    );
  }
}

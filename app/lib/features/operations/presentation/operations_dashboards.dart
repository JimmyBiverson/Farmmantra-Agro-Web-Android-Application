import 'package:flutter/material.dart';

import '../../../core/enums/user_role.dart';
import '../../../core/utils/formatters.dart';
import '../../../screens/franchise/customers/customer_list_screen.dart';
import '../../../widgets/common/dashboard_donut.dart';
import '../../../widgets/common/dashboard_ui.dart';
import 'field_reports_screen.dart';
import 'outlet_work.dart';
import 'requests_screen.dart';
import 'returns_screen.dart';
import 'reviews_targets_screen.dart';
import 'workspace_ui.dart';

class RoleOperationsDashboard extends StatelessWidget {
  const RoleOperationsDashboard({
    super.key,
    required this.role,
    required this.onRefresh,
    required this.onSync,
    this.name,
    this.summary,
    this.error,
    this.queuedCounts,
  });

  final UserRole role;
  final String? name, error;
  final Map<String, dynamic>? summary;
  final int? queuedCounts;
  final Future<void> Function() onRefresh, onSync;

  @override
  Widget build(BuildContext context) {
    void open(Widget screen) async {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => screen));
      if (context.mounted) await onRefresh();
    }

    return DashboardScaffold(
      onRefresh: onRefresh,
      children: [
        DashboardGreeting(
          role: role == UserRole.salesHead
              ? 'Sales & Marketing Head'
              : role.displayName,
          name: name,
        ),
        if (summary == null && error == null) const LinearProgressIndicator(),
        if (error != null)
          DashboardLink(
            icon: Icons.refresh,
            title: 'Refresh dashboard',
            subtitle: error,
            onTap: onRefresh,
          ),
        ...switch (role) {
          UserRole.salesHead => _salesHead(open),
          UserRole.fieldAgronomist => _agronomist(open),
          UserRole.operationsManager => _operations(open),
          UserRole.officeSales => _office(context, open),
          _ => const <Widget>[],
        },
      ],
    );
  }

  String _amount(String key) =>
      summary?[key] == null ? '—' : Formatters.currency(summary![key]);
  String _count(String key) => summary?[key]?.toString() ?? '—';

  Map<String, dynamic>? _activity(String period) {
    for (final row in _rows(summary?['activity_totals'])) {
      if (row['period'] == period) return row;
    }
    return null;
  }

  double? _fraction(Map<String, dynamic>? row, String actual, String plan) {
    final total = Formatters.toDouble(row?[plan]);
    return total > 0 ? Formatters.toDouble(row?[actual]) / total : null;
  }

  String _ratio(Map<String, dynamic>? row, String actual, String plan) {
    if (row == null) return '—';
    if (Formatters.toInt(row[plan]) == 0) return 'None planned';
    return '${row[actual]} of ${row[plan]}';
  }

  double? _achievement(String period) {
    final achievements = summary?['achievements'];
    final entry = achievements is Map ? achievements[period] : null;
    final percentage = entry is Map ? entry['percentage'] : null;
    return percentage == null ? null : Formatters.toDouble(percentage);
  }

  String _percent(double? value) =>
      value == null ? '—' : '${Formatters.quantity(value)}%';

  List<Widget> _salesHead(ValueChanged<Widget> open) {
    final month = _achievement('monthly');
    final week = _activity('This week');
    final last = _activity('Last week');
    final period = _activity('This month');
    return [
      DashboardDonut(
        title: 'Monthly sales target',
        value: _percent(month),
        actionLabel: 'View targets',
        onTap: () => open(const TargetsScreen()),
        showLegend: false,
        segments: dashboardRatioSlices(
          month == null ? null : month / 100,
          filled: 'Achieved',
          remaining: 'Remaining',
        ),
      ),
      DashboardPanel(
        onTap: () => open(const TargetsScreen()),
        child: Row(
          spacing: 10,
          children: [
            for (final (key, label) in const [
              ('weekly', 'Week'),
              ('yearly', 'YTD'),
            ])
              Expanded(
                child: DashboardProgress(
                  label,
                  _achievement(key) == null ? null : _achievement(key)! / 100,
                  value: _percent(_achievement(key)),
                ),
              ),
          ],
        ),
      ),
      DashboardPanel(
        onTap: () => open(_SalesPaymentsOverview(summary: summary)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const DashboardHeading('Franchise payments'),
            const SizedBox(height: 10),
            _MetricPair(
              DashboardMetric('Today', _amount('payments_today')),
              DashboardMetric('This month', _amount('payments_month')),
            ),
          ],
        ),
      ),
      DashboardPanel(
        onTap: () =>
            open(_FieldProgress(records: _rows(summary?['field_progress']))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DashboardProgress(
              'Retailer visits',
              _fraction(week, 'retail_verified', 'retail_planned'),
              value: _ratio(week, 'retail_verified', 'retail_planned'),
            ),
            const SizedBox(height: 8),
            Text('Last week: ${_ratio(last, 'verified', 'planned')}'),
            Text('This month: ${_ratio(period, 'verified', 'planned')}'),
          ],
        ),
      ),
      const DashboardHeading('Priority'),
      DashboardLink(
        icon: Icons.fact_check_outlined,
        title: 'Orders to review',
        value: _count('pending_order_reviews'),
        onTap: () => open(const OrderReviewsScreen()),
      ),
      DashboardLink(
        icon: Icons.assignment_return_outlined,
        title: 'Returns to review',
        value: _count('pending_return_reviews'),
        onTap: () => open(const ReturnsScreen()),
      ),
      DashboardActions(
        actions: [
          DashboardAction(
            Icons.route_outlined,
            'Travel plan',
            () => open(const RequestsScreen(initialType: 'travel')),
          ),
          DashboardAction(
            Icons.inventory_outlined,
            'Weekly stock',
            () => open(const ExportReportsScreen(report: 'franchise_stock')),
          ),
          DashboardAction(
            Icons.receipt_long_outlined,
            'Post expense',
            () => open(const RequestFormScreen(initialType: 'expense')),
          ),
        ],
      ),
    ];
  }

  List<Widget> _agronomist(ValueChanged<Widget> open) {
    final week = _activity('This week');
    final month = _activity('This month');
    final last = _activity('Last week');
    void progress() =>
        open(_FieldProgress(records: _rows(summary?['field_progress'])));
    const icons = [
      Icons.eco_outlined,
      Icons.groups_outlined,
      Icons.storefront_outlined,
      Icons.person_pin_circle_outlined,
      Icons.medical_services_outlined,
    ];
    return [
      DashboardDonut(
        title: 'Weekly field activity',
        value: _ratio(week, 'verified', 'planned'),
        actionLabel: 'View activity',
        onTap: progress,
        segments: dashboardRatioSlices(
          _fraction(week, 'verified', 'planned'),
          filled: 'Verified',
          remaining: 'Remaining',
        ),
      ),
      DashboardPanel(
        onTap: progress,
        child: _MetricPair(
          DashboardProgress(
            'Retailer visits',
            _fraction(week, 'retail_verified', 'retail_planned'),
            value: _ratio(week, 'retail_verified', 'retail_planned'),
          ),
          DashboardMetric(
            'This month',
            _ratio(month, 'verified', 'planned'),
            subtitle: 'Visits verified',
          ),
        ),
      ),
      const DashboardHeading('Log an activity'),
      DashboardActions(
        actions: [
          for (final (index, activity) in fieldActivities.indexed)
            DashboardAction(
              icons[index],
              activity,
              () => open(FieldZonesScreen(activity: activity)),
            ),
        ],
      ),
      FilledButton.icon(
        onPressed: () => open(const FieldZonesScreen()),
        icon: const Icon(Icons.add_a_photo_outlined),
        label: const Text('Capture visit'),
      ),
      OutlinedButton.icon(
        onPressed: () => open(const RequestsScreen(initialType: 'travel')),
        icon: const Icon(Icons.route_outlined),
        label: const Text('Travel plan'),
      ),
      DashboardLink(
        icon: Icons.fact_check_outlined,
        title: 'Last week',
        value: _ratio(last, 'verified', 'planned'),
        onTap: progress,
      ),
    ];
  }

  List<Widget> _operations(ValueChanged<Widget> open) {
    final rows = _rows(summary?['stock_check_outlets']);
    final checked = summary?['outlets_checked'];
    final total = summary?['outlets_total'];
    final fraction = _fraction(summary, 'outlets_checked', 'outlets_total');
    void report() => open(const _StockCheckReport());
    return [
      DashboardDonut(
        title: 'Weekly stock checks',
        value: checked == null || total == null ? '—' : '$checked of $total',
        actionLabel: 'View checks',
        onTap: report,
        legendBeside: true,
        segments: dashboardRatioSlices(
          fraction,
          filled: 'Outlets checked',
          remaining: 'Remaining outlets',
        ),
      ),
      const DashboardHeading('Franchise stock'),
      if (rows.isEmpty)
        const DashboardPanel(
          child: Text('Weekly outlet counts will appear here.'),
        ),
      for (final row in rows.take(3)) _StockCheckLink(row: row, onOpen: open),
      if ((queuedCounts ?? 0) > 0)
        DashboardLink(
          icon: Icons.sync,
          title: queuedCounts == 1
              ? '1 count waiting to sync'
              : '$queuedCounts counts waiting to sync',
          subtitle: 'Retry upload',
          urgent: true,
          onTap: onSync,
        ),
      FilledButton.icon(
        onPressed: () => open(const OutletWork()),
        icon: const Icon(Icons.playlist_add_check),
        label: const Text('Start stock count'),
      ),
      DashboardActions(
        actions: [
          DashboardAction(
            Icons.rule,
            'Review variances',
            () => open(const _StockCheckReport(variancesOnly: true)),
          ),
          DashboardAction(
            Icons.bar_chart_outlined,
            'Weekly stock report',
            report,
          ),
        ],
      ),
    ];
  }

  List<Widget> _office(BuildContext context, ValueChanged<Widget> open) {
    final rows = _rows(summary?['office_recent_sales']);
    final byTier = summary?['office_sales_by_tier'];
    return [
      DashboardDonut(
        title: 'Today’s direct sales',
        value: _amount('office_sales_today'),
        actionLabel: 'View sales',
        onTap: () => open(const _OfficeSalesHistory()),
        segments: [
          if (byTier is Map)
            for (final (label, tier, color) in const [
              ('Retailer', 'retailer', dashboardChartGreen),
              ('Farmer', 'farmer', dashboardChartBlue),
              ('Other', 'other', dashboardChartGold),
            ])
              if (byTier[tier] != null)
                DashboardSlice(
                  label: label,
                  color: color,
                  amount: Formatters.toDouble(byTier[tier]),
                  displayValue: Formatters.compactCurrency(byTier[tier]),
                ),
        ],
      ),
      _MetricPair(
        DashboardPanel(
          color: dashboardLime,
          onTap: () => open(const _OfficeSalesHistory()),
          child: DashboardMetric(
            'Sales today',
            _count('office_sales_count_today'),
          ),
        ),
        DashboardPanel(
          color: Formatters.toInt(summary?['office_low_stock']) > 0
              ? dashboardAmber
              : null,
          onTap: () => open(
            const OutletWork(office: true, stockOnly: true, lowStock: true),
          ),
          child: DashboardMetric('Low stock', _count('office_low_stock')),
        ),
      ),
      const DashboardHeading('Recent sales'),
      if (rows.isEmpty)
        const DashboardPanel(
          child: Text('Recent direct sales will appear here.'),
        ),
      for (final row in rows) _OfficeSaleLink(row: row, onOpen: open),
      DashboardActions(
        actions: [
          DashboardAction(
            Icons.point_of_sale_outlined,
            'New direct sale',
            () => open(const OutletWork(office: true)),
          ),
          DashboardAction(
            Icons.person_add_alt_outlined,
            'Add customer',
            () => showAddCustomerSheet(context),
          ),
          DashboardAction(
            Icons.inventory_2_outlined,
            'View outlet stock',
            () => open(const OutletWork(office: true, stockOnly: true)),
          ),
        ],
      ),
      DashboardLink(
        icon: Icons.inventory_2_outlined,
        title: 'Outlet stock',
        value: '${_count('office_stock_skus')} SKUs',
        onTap: () => open(const OutletWork(office: true, stockOnly: true)),
      ),
    ];
  }
}

List<Map<String, dynamic>> _rows(dynamic value) => value is List
    ? value
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList()
    : [];

class _MetricPair extends StatelessWidget {
  const _MetricPair(this.first, this.second);
  final Widget first, second;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      if (constraints.maxWidth < 265 * scale) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [first, const SizedBox(height: 10), second],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: first),
          const SizedBox(width: 12),
          Expanded(child: second),
        ],
      );
    },
  );
}

class _SalesPaymentsOverview extends StatelessWidget {
  const _SalesPaymentsOverview({required this.summary});
  final Map<String, dynamic>? summary;

  @override
  Widget build(BuildContext context) {
    final overdue = _rows(summary?['overdue_orders']);
    String amount(String key) =>
        summary?[key] == null ? '—' : Formatters.currency(summary![key]);
    return WorkspacePage(
      title: 'Franchise payments',
      child: DashboardScaffold(
        children: [
          DashboardHero(
            label: 'Received this month',
            value: amount('payments_month'),
          ),
          DashboardPanel(
            child: _MetricPair(
              DashboardMetric('Received today', amount('payments_today')),
              DashboardMetric('Overdue', amount('overdue_amount')),
            ),
          ),
          const DashboardHeading('Overdue orders'),
          if (overdue.isEmpty) const Text('No overdue orders in this summary.'),
          for (final order in overdue)
            DashboardPanel(
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${order['number']}'),
                subtitle: Text('${order['days']} days since receipt'),
                trailing: Text(Formatters.currency(order['amount'])),
              ),
            ),
        ],
      ),
    );
  }
}

class _FieldProgress extends StatelessWidget {
  const _FieldProgress({required this.records});
  final List<Map<String, dynamic>> records;

  @override
  Widget build(BuildContext context) => WorkspacePage(
    title: 'Verified field activity',
    child: DashboardScaffold(
      children: [
        if (records.isEmpty)
          const WorkspaceEmpty(
            title: 'No planned activities yet',
            message:
                'Travel plans and their verification results will appear here.',
          ),
        for (final period in ['This week', 'This month', 'Last week'])
          if (records.any((row) => row['period'] == period)) ...[
            DashboardHeading(period),
            for (final row in records.where((row) => row['period'] == period))
              DashboardPanel(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.location_on_outlined),
                  title: Text('${row['title']}'),
                  subtitle: Text(
                    [
                      row['activity'],
                      row['status'],
                    ].whereType<String>().join(' · '),
                  ),
                ),
              ),
          ],
      ],
    ),
  );
}

class _StockCheckLink extends StatelessWidget {
  const _StockCheckLink({required this.row, required this.onOpen});
  final Map<String, dynamic> row;
  final ValueChanged<Widget> onOpen;

  @override
  Widget build(BuildContext context) {
    final id = Formatters.toInt(row['id']);
    final check = row['check_id'];
    final variances = Formatters.toInt(row['variances']);
    final status = check == null
        ? 'Count due'
        : variances == 0
        ? 'Reconciled'
        : '$variances ${variances == 1 ? 'variance' : 'variances'}';
    return DashboardLink(
      icon: Icons.storefront_outlined,
      title: '${row['name']}',
      subtitle: status,
      value: row['stock_value'] == null
          ? null
          : Formatters.currency(row['stock_value']),
      urgent: variances > 0,
      onTap: () => onOpen(
        check == null
            ? OutletWork(initialOutlet: id)
            : _DashboardRecord(
                title: 'Stock count',
                path: 'operations/stock-checks/$check',
                content: _stockDetails,
              ),
      ),
    );
  }

  static List<Widget> _stockDetails(Map<String, dynamic> record) => [
    DashboardHeading('${record['outlet']}'),
    Text(Formatters.dateTime(record['counted_at'])),
    for (final line in _rows(record['lines']))
      DashboardPanel(
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            '${line['product'] ?? line['product_id']} · ${line['sku'] ?? '—'}',
          ),
          subtitle: Text(
            [
              'System ${line['system']} · Counted ${line['count']}',
              if (line['remark'] is String) line['remark'] as String,
            ].join('\n'),
          ),
          trailing: Text('Δ ${line['difference']}'),
        ),
      ),
  ];
}

class _StockCheckReport extends StatelessWidget {
  const _StockCheckReport({this.variancesOnly = false});
  final bool variancesOnly;

  @override
  Widget build(BuildContext context) => _DashboardRecord(
    title: variancesOnly ? 'Stock count variances' : 'Weekly stock report',
    path: 'operations/dashboard',
    content: (record) {
      final rows = _rows(record['stock_check_outlets']).where(
        (row) => !variancesOnly || Formatters.toInt(row['variances']) > 0,
      );
      return [
        if (rows.isEmpty)
          Text(
            variancesOnly
                ? 'No recorded variances this week.'
                : 'No active outlets.',
          ),
        for (final row in rows)
          _StockCheckLink(
            row: row,
            onOpen: (screen) => openWorkspace(context, screen),
          ),
      ];
    },
  );
}

class _OfficeSalesHistory extends StatelessWidget {
  const _OfficeSalesHistory();

  @override
  Widget build(BuildContext context) => WorkspacePage(
    title: 'Direct sales history',
    child: RemoteRecords(
      path: 'operations/office-sales',
      emptyTitle: 'No direct sales yet',
      emptyMessage: 'Sales from your assigned outlet will appear here.',
      builder: (context, row, _) => Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: _OfficeSaleLink(
          row: row,
          onOpen: (screen) => openWorkspace(context, screen),
        ),
      ),
    ),
  );
}

class _OfficeSaleLink extends StatelessWidget {
  const _OfficeSaleLink({required this.row, required this.onOpen});
  final Map<String, dynamic> row;
  final ValueChanged<Widget> onOpen;

  @override
  Widget build(BuildContext context) => DashboardLink(
    icon: Icons.receipt_long_outlined,
    title: '${row['sale_number']}',
    subtitle: Formatters.date(row['sale_date']),
    value: Formatters.currency(row['final_amount']),
    onTap: () => onOpen(
      _DashboardRecord(
        title: 'Direct sale',
        path: 'operations/office-sales/${row['id']}',
        content: _saleDetails,
      ),
    ),
  );

  static List<Widget> _saleDetails(Map<String, dynamic> record) => [
    DashboardHero(
      label: '${record['sale_number']}',
      value: Formatters.currency(record['final_amount']),
      subtitle: Formatters.date(record['sale_date']),
    ),
    DashboardPanel(
      child: _MetricPair(
        DashboardMetric(
          'Customer',
          record['customer']?['name']?.toString() ?? 'Walk-in',
        ),
        DashboardMetric(
          'Payment',
          '${record['payment_method']}'.replaceAll('_', ' '),
        ),
      ),
    ),
    const DashboardHeading('Products'),
    for (final item in _rows(record['items']))
      DashboardPanel(
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('${item['product']?['name'] ?? 'Product'}'),
          subtitle: Text(
            '${item['quantity']} × ${Formatters.currency(item['unit_price'])}',
          ),
        ),
      ),
  ];
}

class _DashboardRecord extends StatefulWidget {
  const _DashboardRecord({
    required this.title,
    required this.path,
    required this.content,
  });
  final String title, path;
  final List<Widget> Function(Map<String, dynamic>) content;

  @override
  State<_DashboardRecord> createState() => _DashboardRecordState();
}

class _DashboardRecordState extends State<_DashboardRecord> {
  Map<String, dynamic>? record;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final api = operationsApi(context);
    try {
      final response = await api.get(widget.path);
      if (mounted) {
        setState(() {
          record = Map<String, dynamic>.from(response['data']);
          error = null;
        });
      }
    } catch (failure) {
      if (mounted) setState(() => error = operationError(failure));
    } finally {
      api.dispose();
    }
  }

  @override
  Widget build(BuildContext context) => WorkspacePage(
    title: widget.title,
    child: DashboardScaffold(
      onRefresh: load,
      children: [
        if (error != null)
          DashboardLink(
            icon: Icons.refresh,
            title: 'Try again',
            subtitle: error,
            onTap: load,
          )
        else if (record == null)
          const LinearProgressIndicator(),
        if (record != null) ...widget.content(record!),
      ],
    ),
  );
}

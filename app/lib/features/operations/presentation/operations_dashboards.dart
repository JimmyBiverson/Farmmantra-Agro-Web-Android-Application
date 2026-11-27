import 'package:flutter/material.dart';

import '../../../core/enums/user_role.dart';
import '../../../core/utils/formatters.dart';
import '../../../screens/franchise/customers/customer_list_screen.dart';
import '../../../widgets/common/dashboard_donut.dart';
import '../../../widgets/common/dashboard_sort_strip.dart';
import '../../../widgets/common/dashboard_ui.dart';
import 'field_reports_screen.dart';
import 'outlet_work.dart';
import 'requests_screen.dart';
import 'returns_screen.dart';
import 'reviews_targets_screen.dart';
import 'workspace_ui.dart';

class RoleOperationsDashboard extends StatefulWidget {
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
  State<RoleOperationsDashboard> createState() =>
      _RoleOperationsDashboardState();
}

class _RoleOperationsDashboardState extends State<RoleOperationsDashboard> {
  String? _sort;
  Map<String, dynamic>? get summary => widget.summary;

  DashboardSortStrip _sortStrip(List<String> options) => DashboardSortStrip(
    options: options,
    selected: _sort ?? options.first,
    onSelected: (selection) => setState(() => _sort = selection),
  );

  @override
  Widget build(BuildContext context) {
    void open(Widget screen) async {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => screen));
      if (context.mounted) await widget.onRefresh();
    }

    return DashboardScaffold(
      onRefresh: widget.onRefresh,
      children: [
        DashboardGreeting(
          role: widget.role == UserRole.salesHead
              ? 'Sales & Marketing Head'
              : widget.role.displayName,
          name: widget.name,
          subtitle: switch (widget.role) {
            UserRole.salesHead => 'Sales, retail growth & channel operations',
            UserRole.fieldAgronomist =>
              'On-farm support, demonstrations & crop advisory',
            _ => null,
          },
        ),
        if (summary == null && widget.error == null)
          const LinearProgressIndicator(),
        if (widget.error != null)
          DashboardLink(
            icon: Icons.refresh,
            title: 'Refresh dashboard',
            subtitle: widget.error,
            onTap: widget.onRefresh,
          ),
        ...switch (widget.role) {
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
      summary?[key] == null ? '—' : Formatters.compactCurrency(summary![key]);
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
    return '${Formatters.quantity(row[actual])}/${Formatters.quantity(row[plan])}';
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
    final reviews = Formatters.toInt(summary?['pending_order_reviews']);
    final result = _fraction(week, 'retail_verified', 'retail_planned');
    final records = _rows(summary?['field_progress']);
    void viewReviews() => open(const OrderReviewsScreen());
    return [
      DashboardChartPair(
        primary: DashboardDonut(
          title: 'Monthly sales target',
          value: _percent(month),
          actionLabel: 'View targets',
          onTap: () => open(const TargetsScreen()),
          footer: Text(
            'Week ${_percent(_achievement('weekly'))} · YTD ${_percent(_achievement('yearly'))}',
            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700),
            textAlign: TextAlign.center,
          ),
          segments: _comparisonSlices(
            'Achieved',
            'Gap',
            month,
            100,
            percent: true,
          ),
        ),
        secondary: DashboardDonut(
          title: 'Last week’s visits',
          value: _ratio(last, 'verified', 'planned'),
          actionLabel: 'View visits',
          onTap: () => open(
            _FieldProgress(
              title: 'Last week’s visits',
              records: records
                  .where((row) => row['period'] == 'Last week')
                  .toList(),
            ),
          ),
          segments: _comparisonSlices(
            'Verified',
            'Remaining',
            last?['verified'],
            last?['planned'],
            secondary: true,
          ),
        ),
      ),
      DashboardPanel(
        onTap: () => open(_SalesPaymentsOverview(summary: summary)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              spacing: 8,
              children: [
                Icon(Icons.payments_outlined, color: dashboardForest),
                Expanded(child: DashboardHeading('Franchise payments')),
                Icon(Icons.chevron_right, size: 18),
              ],
            ),
            const SizedBox(height: 10),
            _MetricPair(
              DashboardMetric('Today', _amount('payments_today')),
              DashboardMetric('This month', _amount('payments_month')),
            ),
          ],
        ),
      ),
      if (reviews > 0)
        DashboardLink(
          icon: Icons.notifications_active_outlined,
          title: reviews == 1
              ? '1 order review needs attention'
              : '$reviews order reviews need attention',
          urgent: true,
          alertId: 'sales-head-order-reviews',
          onTap: viewReviews,
        ),
      _MetricPair(
        DashboardPanel(
          color: dashboardLime,
          onTap: viewReviews,
          child: DashboardMetric(
            'Order reviews',
            _count('pending_order_reviews'),
          ),
        ),
        DashboardPanel(
          color: dashboardLime,
          onTap: () => open(const ReturnsScreen()),
          child: DashboardMetric('Returns', _count('pending_return_reviews')),
        ),
      ),
      DashboardLink(
        icon: Icons.storefront_outlined,
        title: 'Retailer visit progress',
        value: result == null
            ? _ratio(week, 'retail_verified', 'retail_planned')
            : "${_ratio(week, 'retail_verified', 'retail_planned')} (${_percent(result * 100)})",
        onTap: () => open(
          _FieldProgress(
            title: 'Retailer visit progress',
            records: records
                .where((row) => row['activity'] == 'Retailer visit')
                .toList(),
          ),
        ),
      ),
      const DashboardHeading('Quick actions'),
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
    final fieldRecords = _rows(summary?['field_progress']);
    final sortField = switch (_sort) {
      'Activity' => 'activity',
      'Status' => 'status',
      _ => null,
    };
    if (sortField != null) {
      fieldRecords.sort((a, b) => _compareRecordText(a, b, sortField));
    }
    final latest = fieldRecords.where((row) => row['period'] == 'This week');
    void progress() => open(_FieldProgress(records: fieldRecords));
    const icons = [
      Icons.eco_outlined,
      Icons.groups_outlined,
      Icons.storefront_outlined,
      Icons.person_pin_circle_outlined,
      Icons.medical_services_outlined,
    ];
    return [
      DashboardChartPair(
        primary: DashboardDonut(
          title: 'Weekly field activity',
          value: _ratio(week, 'verified', 'planned'),
          actionLabel: 'View activity',
          onTap: progress,
          segments: _comparisonSlices(
            'Verified',
            'Remaining',
            week?['verified'],
            week?['planned'],
          ),
        ),
        secondary: DashboardDonut(
          title: 'Retailer visits',
          value: _ratio(week, 'retail_verified', 'retail_planned'),
          actionLabel: 'View retailer visits',
          onTap: () => open(
            _FieldProgress(
              title: 'Retailer visits',
              records: fieldRecords
                  .where(
                    (row) =>
                        row['period'] == 'This week' &&
                        row['activity'] == 'Retailer visit',
                  )
                  .toList(),
            ),
          ),
          segments: _comparisonSlices(
            'Verified',
            'Remaining',
            week?['retail_verified'],
            week?['retail_planned'],
            secondary: true,
          ),
        ),
      ),
      DashboardPanel(
        onTap: progress,
        child: _MetricPair(
          DashboardMetric('This month', _ratio(month, 'verified', 'planned')),
          DashboardMetric('Last week', _ratio(last, 'verified', 'planned')),
        ),
      ),
      const DashboardHeading('Quick actions'),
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
      DashboardLink(
        icon: Icons.route_outlined,
        title: 'Travel plan',
        onTap: () => open(const RequestsScreen(initialType: 'travel')),
      ),
      _sortStrip(const ['Recent', 'Activity', 'Status']),
      for (final row in latest.take(3))
        DashboardLink(
          icon: Icons.location_on_outlined,
          title: row['title']?.toString() ?? 'Field visit',
          subtitle: row['activity']?.toString(),
          value: row['status']?.toString(),
          onTap: progress,
        ),
      OutlinedButton.icon(
        onPressed: () => open(const FieldZonesScreen()),
        icon: const Icon(Icons.add_a_photo_outlined),
        label: const Text('Capture visit'),
      ),
    ];
  }

  List<Widget> _operations(ValueChanged<Widget> open) {
    final rows = _rows(summary?['stock_check_outlets']);
    final checked = summary?['outlets_checked'];
    final total = summary?['outlets_total'];
    final assessed = rows.where((row) => row['variances'] != null);
    final reconciled = assessed
        .where((row) => Formatters.toInt(row['variances']) == 0)
        .length;
    final counts = assessed.length;
    rows.sort(
      (a, b) => switch (_sort) {
        'Outlet' => _compareRecordText(a, b, 'name'),
        'Variance' => Formatters.toInt(
          b['variances'],
        ).compareTo(Formatters.toInt(a['variances'])),
        _ => _compareRecordText(b, a, 'counted_at'),
      },
    );
    void report() => open(const _StockCheckReport());
    void variances() => open(const _StockCheckReport(variancesOnly: true));
    return [
      DashboardChartPair(
        primary: DashboardDonut(
          title: 'Weekly stock checks',
          value: checked == null || total == null ? '—' : '$checked/$total',
          actionLabel: 'View checks',
          onTap: report,
          segments: _comparisonSlices(
            'Checked',
            'Pending',
            checked,
            total,
            gapColor: dashboardChartGold,
          ),
        ),
        secondary: DashboardDonut(
          title: 'Count results',
          value: summary == null ? '—' : '$reconciled/$counts',
          actionLabel: 'View count results',
          onTap: () => open(const _StockCheckReport(countedOnly: true)),
          segments: _comparisonSlices(
            'Reconciled',
            'Variance',
            reconciled,
            counts,
            fillColor: const Color(0xff54cb7d),
            gapColor: const Color(0xff7f87ed),
          ),
        ),
      ),
      if ((widget.queuedCounts ?? 0) > 0)
        DashboardLink(
          icon: Icons.sync,
          title: widget.queuedCounts == 1
              ? '1 count waiting to sync'
              : '${widget.queuedCounts} counts waiting to sync',
          subtitle: 'Retry upload',
          urgent: true,
          alertId: 'operations-counts-pending-sync',
          onTap: widget.onSync,
        ),
      const DashboardHeading('Franchise stock'),
      if (rows.isEmpty)
        const DashboardPanel(
          child: Text('Weekly outlet counts will appear here.'),
        ),
      if (rows.isNotEmpty)
        DashboardPanel(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
          child: Column(
            children: [
              for (final (index, row) in rows.take(3).indexed) ...[
                if (index > 0) const Divider(height: 1),
                _StockCheckLink(row: row, onOpen: open, grouped: true),
              ],
            ],
          ),
        ),
      const DashboardHeading('Quick actions'),
      DashboardActions(
        actions: [
          DashboardAction(
            Icons.playlist_add_check,
            'Start count',
            () => open(const OutletWork()),
          ),
          DashboardAction(Icons.rule, 'Review variances', variances),
          DashboardAction(Icons.bar_chart_outlined, 'Stock report', report),
        ],
      ),
      _sortStrip(const ['Recent', 'Outlet', 'Variance']),
    ];
  }

  List<Widget> _office(BuildContext context, ValueChanged<Widget> open) {
    final rows = _rows(summary?['office_recent_sales']).take(4).toList();
    final latest = rows.firstOrNull;
    final salesTotal = rows.fold<double>(
      0,
      (total, row) => total + Formatters.toDouble(row['final_amount']),
    );
    final sorted = rows.indexed.toList();
    switch (_sort) {
      case 'Amount':
        sorted.sort(
          (a, b) => Formatters.toDouble(
            b.$2['final_amount'],
          ).compareTo(Formatters.toDouble(a.$2['final_amount'])),
        );
      case 'Invoice':
        sorted.sort((a, b) => _compareRecordText(a.$2, b.$2, 'sale_number'));
    }
    final byTier = summary?['office_sales_by_tier'];
    void history() => open(const _OfficeSalesHistory());
    void stock() => open(const OutletWork(office: true, stockOnly: true));
    const colors = [
      dashboardChartGreen,
      Color(0xff78bd95),
      Color(0xff008d81),
      dashboardChartGold,
    ];
    return [
      DashboardChartPair(
        primary: DashboardDonut(
          title: 'Today’s direct sales',
          value: _amount('office_sales_today'),
          actionLabel: 'View sales',
          onTap: history,
          segments: [
            if (byTier is Map)
              for (final (label, tier, color) in const [
                ('Retailer', 'retailer', Color(0xff008d81)),
                ('Farmer', 'farmer', dashboardChartGold),
                ('Other', 'other', dashboardChartBlue),
              ])
                if (byTier[tier] != null &&
                    (tier != 'other' || Formatters.toDouble(byTier[tier]) > 0))
                  DashboardSlice(
                    label: label,
                    color: color,
                    amount: Formatters.toDouble(byTier[tier]),
                    displayValue: Formatters.compactCurrency(byTier[tier]),
                  ),
          ],
        ),
        secondary: DashboardDonut(
          title: 'Recent sales',
          value: rows.isEmpty ? '—' : Formatters.compactCurrency(salesTotal),
          actionLabel: 'View recent sales',
          onTap: history,
          footer: rows.isEmpty
              ? null
              : Text(
                  rows.length == 1
                      ? 'Latest invoice'
                      : 'Last ${rows.length} invoices',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 10),
                ),
          segments: [
            for (final (index, sale) in sorted)
              DashboardSlice(
                label: sale['sale_number']?.toString() ?? 'Sale',
                amount: Formatters.toDouble(sale['final_amount']),
                displayValue: Formatters.compactCurrency(sale['final_amount']),
                color: colors[index],
                onTap: () => open(_OfficeSaleLink.details(sale)),
              ),
          ],
        ),
      ),
      _MetricPair(
        DashboardPanel(
          color: dashboardLime,
          onTap: history,
          child: DashboardMetric(
            'Sales today',
            _count('office_sales_count_today'),
          ),
        ),
        DashboardLink(
          icon: Icons.inventory_2_outlined,
          title: 'Low-stock SKUs',
          value: _count('office_low_stock'),
          urgent: Formatters.toInt(summary?['office_low_stock']) > 0,
          alertId: 'office-low-stock',
          onTap: () => open(
            const OutletWork(office: true, stockOnly: true, lowStock: true),
          ),
        ),
      ),
      _MetricPair(
        DashboardPanel(
          color: dashboardLime,
          onTap: stock,
          child: DashboardMetric(
            'Outlet stock',
            '${_count('office_stock_skus')} SKUs',
          ),
        ),
        DashboardPanel(
          color: dashboardLime,
          onTap: latest == null
              ? history
              : () => open(_OfficeSaleLink.details(latest)),
          child: DashboardMetric(
            'Latest sale',
            latest == null
                ? '—'
                : "${latest['sale_number']} · ${Formatters.compactCurrency(latest['final_amount'])}",
          ),
        ),
      ),
      const DashboardHeading('Shortcuts'),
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
            stock,
          ),
        ],
      ),
      _sortStrip(const ['Newest', 'Amount', 'Invoice']),
    ];
  }
}

int _compareRecordText(
  Map<String, dynamic> a,
  Map<String, dynamic> b,
  String key,
) => (a[key]?.toString().toLowerCase() ?? '').compareTo(
  b[key]?.toString().toLowerCase() ?? '',
);

List<DashboardSlice> _comparisonSlices(
  String firstLabel,
  String secondLabel,
  Object? observed,
  Object? expected, {
  bool secondary = false,
  bool percent = false,
  Color? fillColor,
  Color? gapColor,
}) {
  if (observed == null || expected == null) return const [];
  final total = Formatters.toDouble(
    expected,
  ).clamp(0.0, double.infinity).toDouble();
  final actual = Formatters.toDouble(observed);
  final fill = actual.clamp(0.0, total).toDouble();
  final gap = total - fill;
  String label(double value) =>
      '${Formatters.quantity(value)}${percent ? '%' : ''}';
  return [
    DashboardSlice(
      label: firstLabel,
      amount: fill,
      color:
          fillColor ??
          (secondary ? const Color(0xff4741c5) : dashboardChartGreen),
      displayValue: label(actual),
    ),
    DashboardSlice(
      label: secondLabel,
      amount: gap,
      color:
          gapColor ??
          (secondary ? const Color(0xffbbb9f5) : const Color(0xffaddeb7)),
      displayValue: label(gap),
    ),
  ];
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
  const _FieldProgress({
    required this.records,
    this.title = 'Verified field activity',
  });
  final List<Map<String, dynamic>> records;
  final String title;

  @override
  Widget build(BuildContext context) => WorkspacePage(
    title: title,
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
  const _StockCheckLink({
    required this.row,
    required this.onOpen,
    this.grouped = false,
  });
  final Map<String, dynamic> row;
  final ValueChanged<Widget> onOpen;
  final bool grouped;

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
    void open() => onOpen(
      check == null
          ? OutletWork(initialOutlet: id)
          : _DashboardRecord(
              title: 'Stock count',
              path: 'operations/stock-checks/$check',
              content: _stockDetails,
            ),
    );
    if (grouped) {
      return ListTile(
        dense: true,
        minTileHeight: 44,
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.storefront_outlined, color: dashboardForest),
        title: Text(row['name']?.toString() ?? 'Outlet'),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                color: check == null
                    ? dashboardAmber
                    : variances == 0
                    ? dashboardLime
                    : const Color(0xffffdfdd),
              ),
              child: Text(
                status,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: variances > 0
                      ? const Color(0xff8d251d)
                      : dashboardForest,
                ),
              ),
            ),
            const Icon(Icons.chevron_right, size: 18),
          ],
        ),
        onTap: open,
      );
    }
    return DashboardLink(
      icon: Icons.storefront_outlined,
      title: '${row['name']}',
      subtitle: status,
      value: row['stock_value'] == null
          ? null
          : Formatters.currency(row['stock_value']),
      urgent: variances > 0,
      onTap: open,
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
  const _StockCheckReport({
    this.variancesOnly = false,
    this.countedOnly = false,
  });
  final bool variancesOnly, countedOnly;

  @override
  Widget build(BuildContext context) => _DashboardRecord(
    title: variancesOnly
        ? 'Stock count variances'
        : countedOnly
        ? 'Count results'
        : 'Weekly stock report',
    path: 'operations/dashboard',
    content: (record) {
      final rows = _rows(record['stock_check_outlets']).where((row) {
        if (variancesOnly) return Formatters.toInt(row['variances']) > 0;
        return !countedOnly || row['check_id'] != null;
      });
      return [
        if (rows.isEmpty)
          Text(
            variancesOnly
                ? 'No recorded variances this week.'
                : countedOnly
                ? 'No completed counts this week.'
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
    onTap: () => onOpen(details(row)),
  );

  static Widget details(Map<String, dynamic> sale) => _DashboardRecord(
    title: 'Direct sale',
    path: 'operations/office-sales/${sale['id']}',
    content: _saleDetails,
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

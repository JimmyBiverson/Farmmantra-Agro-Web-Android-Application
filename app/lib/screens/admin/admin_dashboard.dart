import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/constants/api_endpoints.dart';
import '../../core/utils/formatters.dart';
import '../../features/operations/presentation/field_reports_screen.dart';
import '../../features/operations/presentation/requests_screen.dart';
import '../../features/operations/presentation/returns_screen.dart';
import '../../features/operations/presentation/reviews_targets_screen.dart';
import '../../features/operations/presentation/workspace_ui.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/common/dashboard_donut.dart';
import '../../widgets/common/dashboard_ui.dart';

class AdminDashboard extends StatelessWidget {
  const AdminDashboard({
    super.key,
    required this.summary,
    required this.onRefresh,
    this.error,
  });

  final Map<String, dynamic>? summary;
  final Future<void> Function() onRefresh;
  final String? error;

  String _money(String field) =>
      summary?[field] == null ? '—' : Formatters.currency(summary?[field]);

  Future<void> _openAdmin(BuildContext context, String path) async {
    final base = Uri.parse(ApiEndpoints.baseUrl);
    final url = base.replace(path: path, query: null, fragment: null);
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // The browser can be unavailable or disabled on the device.
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to open the admin website.')),
      );
    }
  }

  void _reviewQueue(BuildContext context) => openWorkspace(
    context,
    WorkspacePage(
      title: 'Review queue',
      child: DashboardScaffold(
        children: [
          DashboardLink(
            icon: Icons.fact_check_outlined,
            title: 'Order approvals',
            value: summary?['pending_order_reviews']?.toString(),
            onTap: () => openWorkspace(context, const OrderReviewsScreen()),
          ),
          DashboardLink(
            icon: Icons.assignment_return_outlined,
            title: 'Goods returns',
            value: summary?['pending_return_reviews']?.toString(),
            onTap: () => openWorkspace(context, const ReturnsScreen()),
          ),
          DashboardLink(
            icon: Icons.approval_outlined,
            title: 'Funds & travel approvals',
            value: summary?['pending_requests']?.toString(),
            onTap: () => openWorkspace(context, const RequestsScreen()),
          ),
        ],
      ),
    ),
  );

  void _invoiceQueue(BuildContext context, List<Map> invoices) => openWorkspace(
    context,
    WorkspacePage(
      title: 'Pending EFRIS invoices',
      child: DashboardScaffold(
        children: [
          if (invoices.isEmpty)
            const DashboardPanel(child: Text('No pending EFRIS invoices.')),
          for (final invoice in invoices)
            DashboardLink(
              icon: Icons.receipt_long_outlined,
              title: invoice['order_number']?.toString() ?? 'Order',
              onTap: () => context.push(
                '/staff/order-detail',
                extra: invoice['id'].toString(),
              ),
            ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final name = context.watch<AuthProvider>().user?.name;
    final approvals = [
      ('Orders', 'pending_order_reviews', dashboardChartGreen),
      ('Returns', 'pending_return_reviews', dashboardChartBlue),
      ('Requests', 'pending_requests', dashboardChartGold),
    ];
    final reviewCount = approvals.fold(
      0.0,
      (total, entry) => total + Formatters.toDouble(summary?[entry.$2]),
    );
    final budgetUsed = summary?['budget_used_percentage'];
    final invoices = (summary?['pending_invoices'] as List?)
        ?.whereType<Map>()
        .toList();

    return DashboardScaffold(
      onRefresh: onRefresh,
      children: [
        DashboardGreeting(
          role: 'System Administrator',
          name: name,
          subtitle: 'Mobile overview',
        ),
        if (error != null)
          DashboardLink(
            icon: Icons.refresh,
            title: 'Refresh dashboard',
            subtitle: error,
            onTap: onRefresh,
          ),
        if (summary == null && error == null)
          const LinearProgressIndicator(semanticsLabel: 'Loading dashboard'),
        DashboardDonut(
          title: 'Pending approvals',
          value: summary == null ? '—' : Formatters.quantity(reviewCount),
          actionLabel: 'Open review queue',
          legendBeside: true,
          onTap: () => _reviewQueue(context),
          segments: [
            for (final (label, key, color) in approvals)
              DashboardSlice(
                label: label,
                amount: Formatters.toDouble(summary?[key]),
                color: color,
                displayValue: summary?[key]?.toString() ?? '—',
              ),
          ],
        ),
        DashboardPanel(
          onTap: () => _openAdmin(context, '/admin/payments'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const DashboardHeading('Franchise payments'),
              const SizedBox(height: 10),
              Row(
                spacing: 12,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: DashboardMetric('Today', _money('payments_today')),
                  ),
                  Expanded(
                    child: DashboardMetric(
                      'This month',
                      _money('payments_month'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        DashboardPanel(
          onTap: () => openWorkspace(
            context,
            const RequestsScreen(initialType: 'budget'),
          ),
          child: Row(
            spacing: 14,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: DashboardProgress(
                  'Budget vs actual',
                  budgetUsed == null
                      ? null
                      : Formatters.toNum(budgetUsed).toDouble() / 100,
                ),
              ),
              Expanded(
                child: DashboardMetric(
                  'Monthly expenses',
                  _money('monthly_expenses'),
                ),
              ),
            ],
          ),
        ),
        DashboardLink(
          icon: Icons.warning_amber_rounded,
          title: 'Overdue > 15 days',
          value: _money('overdue_amount'),
          urgent: Formatters.toNum(summary?['overdue_amount']) > 0,
          onTap: () => openWorkspace(
            context,
            const ExportReportsScreen(report: 'outstanding'),
          ),
        ),
        DashboardLink(
          icon: Icons.receipt_long_outlined,
          title: 'Pending EFRIS invoices',
          value: invoices?.length.toString() ?? '—',
          onTap: () => _invoiceQueue(context, invoices ?? const []),
        ),
        DashboardLink(
          icon: Icons.open_in_browser,
          title: 'Open admin on web',
          onTap: () => _openAdmin(context, '/dashboard'),
        ),
        const DashboardHeading('Reports'),
        for (final entry in const [
          (Icons.warehouse_outlined, 'Central stock', 'warehouse'),
          (Icons.store_outlined, 'Franchise stock', 'franchise_stock'),
          (Icons.calendar_today_outlined, 'Franchise ageing', 'outstanding'),
          (Icons.show_chart, 'Combined sales', 'sales'),
        ])
          DashboardLink(
            icon: entry.$1,
            title: entry.$2,
            onTap: () =>
                openWorkspace(context, ExportReportsScreen(report: entry.$3)),
          ),
      ],
    );
  }
}

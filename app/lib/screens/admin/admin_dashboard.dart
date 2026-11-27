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
    final budgetShare = budgetUsed == null
        ? null
        : Formatters.toDouble(budgetUsed) / 100;
    final invoices = (summary?['pending_invoices'] as List?)
        ?.whereType<Map>()
        .toList();

    return DashboardScaffold(
      onRefresh: onRefresh,
      children: [
        DashboardGreeting(role: 'System Administrator', name: name),
        if (error != null)
          DashboardLink(
            icon: Icons.refresh,
            title: 'Refresh dashboard',
            subtitle: error,
            onTap: onRefresh,
          ),
        if (summary == null && error == null)
          const LinearProgressIndicator(semanticsLabel: 'Loading dashboard'),
        DashboardChartPair(
          primary: DashboardDonut(
            title: 'Pending approvals',
            value: summary == null ? '—' : Formatters.quantity(reviewCount),
            actionLabel: 'Open review queue',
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
          secondary: DashboardDonut(
            title: 'Budget used',
            value: budgetUsed == null
                ? '—'
                : '${Formatters.quantity(budgetUsed)}%',
            actionLabel: 'View budget',
            onTap: () => openWorkspace(
              context,
              const RequestsScreen(initialType: 'budget'),
            ),
            segments: dashboardRatioSlices(
              budgetShare,
              filled: 'Used',
              remaining: 'Remaining',
            ),
          ),
        ),
        Row(
          spacing: 8,
          children: [
            for (final (label, field, icon) in const [
              (
                'Payments today',
                'payments_today',
                Icons.account_balance_wallet_outlined,
              ),
              (
                'Payments this month',
                'payments_month',
                Icons.payments_outlined,
              ),
            ])
              Expanded(
                child: DashboardPanel(
                  color: dashboardLime,
                  onTap: () => _openAdmin(context, '/admin/payments'),
                  child: DashboardMetric(label, _money(field), icon: icon),
                ),
              ),
          ],
        ),
        Row(
          spacing: 8,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: DashboardPanel(
                onTap: () => openWorkspace(
                  context,
                  const RequestsScreen(initialType: 'expense'),
                ),
                child: DashboardMetric(
                  'Monthly expenses',
                  _money('monthly_expenses'),
                  icon: Icons.receipt_long_outlined,
                ),
              ),
            ),
            Expanded(
              child: DashboardPanel(
                onTap: () => _invoiceQueue(context, invoices ?? const []),
                child: DashboardMetric(
                  'Pending EFRIS invoices',
                  invoices?.length.toString() ?? '—',
                  icon: Icons.receipt_outlined,
                ),
              ),
            ),
          ],
        ),
        DashboardLink(
          icon: Icons.warning_amber_rounded,
          title: 'Overdue > 15 days',
          value: _money('overdue_amount'),
          urgent: Formatters.toNum(summary?['overdue_amount']) > 0,
          alertId: 'admin-overdue',
          alertVersion: summary?['overdue_amount']?.toString(),
          onTap: () => openWorkspace(
            context,
            const ExportReportsScreen(report: 'outstanding'),
          ),
        ),
        DashboardLink(
          icon: Icons.open_in_browser,
          title: 'Open admin on web',
          onTap: () => _openAdmin(context, '/dashboard'),
        ),
        const DashboardHeading('Reports'),
        DashboardActions(
          actions: [
            for (final (icon, label, report) in const [
              (Icons.warehouse_outlined, 'Stock report', 'warehouse'),
              (Icons.calendar_today_outlined, 'Ageing report', 'outstanding'),
              (Icons.show_chart, 'Sales report', 'sales'),
            ])
              DashboardAction(
                icon,
                label,
                () =>
                    openWorkspace(context, ExportReportsScreen(report: report)),
              ),
          ],
        ),
        DashboardLink(
          icon: Icons.store_outlined,
          title: 'Franchise stock',
          onTap: () => openWorkspace(
            context,
            const ExportReportsScreen(report: 'franchise_stock'),
          ),
        ),
      ],
    );
  }
}

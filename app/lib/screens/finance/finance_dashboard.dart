import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/utils/formatters.dart';
import '../../features/operations/data/operations_api.dart';
import '../../features/operations/presentation/field_reports_screen.dart';
import '../../features/operations/presentation/requests_screen.dart';
import '../../features/operations/presentation/workspace_ui.dart';
import '../../providers/auth_provider.dart';
import '../../providers/payment_provider.dart';
import '../../widgets/common/dashboard_donut.dart';
import '../../widgets/common/dashboard_ui.dart';
import 'finance_shell.dart';

class FinanceDashboard extends StatefulWidget {
  const FinanceDashboard({super.key});

  @override
  State<FinanceDashboard> createState() => _FinanceDashboardState();
}

class _FinanceDashboardState extends State<FinanceDashboard> {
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

  Future<void> _refresh() => _pending ??= _fetch().whenComplete(() {
    _pending = null;
  });

  Future<void> _fetch() async {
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
    final payments = context.read<PaymentProvider>();
    await Future.wait<void>([_refresh(), payments.loadFinanceDashboard()]);
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => screen));
    if (mounted) await _refresh();
  }

  String _money(String key) => Formatters.compactCurrency(_summary?[key]);
  String _number(String key) => _summary?[key]?.toString() ?? '—';

  @override
  Widget build(BuildContext context) {
    final name = context.watch<AuthProvider>().user?.name;
    final paymentStats = context
        .watch<PaymentProvider>()
        .financeDashboard['summary'];
    final pendingPayments = paymentStats is Map
        ? paymentStats['pending_payments_count']
        : null;
    final invoices = (_summary?['pending_invoices'] as List?)
        ?.whereType<Map>()
        .toList();
    final budget = _summary?['budget_used_percentage'];
    final budgetUse = budget == null
        ? null
        : Formatters.toNum(budget).toDouble() / 100;
    void history() => FinanceTabScope.of(context)?.onSwitchTab(2);
    void checks() => FinanceTabScope.of(context)?.onSwitchTab(1);
    void expenses() => _open(const RequestsScreen(initialType: 'expense'));
    void budgetReport() => _open(const RequestsScreen(initialType: 'budget'));
    void invoicesQueue() =>
        _open(_InvoiceQueue(invoices: invoices ?? const [], api: _api));

    return DashboardScaffold(
      onRefresh: _reload,
      children: [
        DashboardGreeting(role: 'Finance', name: name),
        if (_summary == null && _error == null)
          const LinearProgressIndicator(semanticsLabel: 'Loading dashboard'),
        if (_error != null)
          DashboardLink(
            icon: Icons.refresh,
            title: 'Refresh dashboard',
            subtitle: _error,
            onTap: _reload,
          ),
        DashboardDonut(
          title: 'Monthly budget used',
          value: budgetUse == null ? '—' : '${(budgetUse * 100).round()}%',
          actionLabel: 'View expenses',
          onTap: expenses,
          showLegend: false,
          segments: dashboardRatioSlices(
            budgetUse,
            filled: 'Expenses',
            remaining: 'Budget remaining',
          ),
        ),
        Row(
          spacing: 8,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: DashboardPanel(
                color: dashboardLime,
                onTap: expenses,
                child: DashboardMetric(
                  'Monthly expenses',
                  _money('monthly_expenses'),
                ),
              ),
            ),
            Expanded(
              child: DashboardPanel(
                onTap: budgetReport,
                child: DashboardMetric(
                  'Monthly budget',
                  _money('monthly_budget'),
                ),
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
                color: const Color(0xffe6f2f8),
                onTap: history,
                child: DashboardMetric(
                  'Payments today',
                  _money('payments_today'),
                ),
              ),
            ),
            Expanded(
              child: DashboardPanel(
                color: const Color(0xffefeafa),
                onTap: history,
                child: DashboardMetric(
                  'Payments this month',
                  _money('payments_month'),
                ),
              ),
            ),
          ],
        ),
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: DashboardPanel(
                color: const Color(0xffefeafa),
                onTap: expenses,
                child: DashboardMetric(
                  'Pending approvals',
                  _number('pending_expenses'),
                ),
              ),
            ),
            Expanded(
              child: DashboardPanel(
                color: dashboardAmber,
                onTap: invoicesQueue,
                child: DashboardMetric(
                  'Pending EFRIS invoices',
                  invoices?.length.toString() ?? '—',
                ),
              ),
            ),
          ],
        ),
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: DashboardPanel(
                color: dashboardLime,
                onTap: () => _open(const RequestsScreen(initialType: 'funds')),
                child: DashboardMetric(
                  'Approved funding',
                  _number('approved_funds'),
                ),
              ),
            ),
            Expanded(
              child: DashboardPanel(
                color: Formatters.toNum(_summary?['overdue_amount']) > 0
                    ? const Color(0xfffde5e4)
                    : null,
                onTap: () =>
                    _open(const ExportReportsScreen(report: 'outstanding')),
                child: DashboardMetric(
                  'Overdue > 15 days',
                  _money('overdue_amount'),
                ),
              ),
            ),
          ],
        ),
        const DashboardHeading('Shortcuts'),
        DashboardActions(
          actions: [
            DashboardAction(
              Icons.account_balance_outlined,
              'Approve payment',
              checks,
            ),
            DashboardAction(
              Icons.receipt_long_outlined,
              'Record expense',
              () => _open(const RequestFormScreen(initialType: 'expense')),
            ),
            DashboardAction(
              Icons.bar_chart_outlined,
              'Budget report',
              budgetReport,
            ),
          ],
        ),
        DashboardLink(
          icon: Icons.account_balance_outlined,
          title: 'Bank payment checks',
          value: pendingPayments?.toString() ?? '—',
          onTap: checks,
        ),
      ],
    );
  }
}

class _InvoiceQueue extends StatefulWidget {
  const _InvoiceQueue({required this.invoices, required this.api});

  final List<Map> invoices;
  final OperationsApi api;

  @override
  State<_InvoiceQueue> createState() => _InvoiceQueueState();
}

class _InvoiceQueueState extends State<_InvoiceQueue> {
  final _saved = <Object?>{};
  bool _saving = false;

  Future<void> _record(Object? id) async {
    if (id == null || _saving) return;
    final form = GlobalKey<FormState>();
    String reference = '';
    final result = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Record issued EFRIS invoice'),
        content: Form(
          key: form,
          child: TextFormField(
            autofocus: true,
            maxLength: 100,
            decoration: const InputDecoration(labelText: 'Invoice reference'),
            onChanged: (value) => reference = value.trim(),
            validator: (_) =>
                reference.isEmpty ? 'Enter the invoice reference' : null,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(dialog, reference);
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (result == null || !mounted) return;
    setState(() => _saving = true);
    try {
      await widget.api.post('operations/invoices/$id', {'reference': result});
      if (mounted) {
        setState(() => _saved.add(id));
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Invoice reference saved.')),
        );
      }
    } catch (error) {
      if (mounted) showOperationError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final remaining = widget.invoices.where(
      (invoice) => !_saved.contains(invoice['id']),
    );
    return WorkspacePage(
      title: 'EFRIS invoice queue',
      child: DashboardScaffold(
        children: [
          if (_saving) const LinearProgressIndicator(),
          if (remaining.isEmpty)
            const WorkspaceEmpty(
              title: 'No invoices awaiting a reference',
              message:
                  'Settled orders will appear here when an EFRIS reference is due.',
              icon: Icons.receipt_long_outlined,
            ),
          for (final invoice in remaining)
            DashboardLink(
              icon: Icons.receipt_long_outlined,
              title: invoice['order_number']?.toString() ?? 'Settled order',
              subtitle: 'Record issued invoice reference',
              onTap: () => _record(invoice['id']),
            ),
        ],
      ),
    );
  }
}

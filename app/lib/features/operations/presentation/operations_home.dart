import 'dart:async';
import 'outlet_work.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/notification_provider.dart';
import '../../../services/notification_service.dart';
import '../../../core/enums/user_role.dart';
import '../../../core/utils/formatters.dart';
import '../../../screens/admin/admin_workspace.dart';
import '../../../screens/admin/admin_dashboard.dart';
import '../../../screens/sales_head/sales_head_workspace.dart';
import '../../../screens/agronomist/agronomist_workspace.dart';
import '../../../screens/warehouse/warehouse_workspace.dart';
import '../../../screens/warehouse/warehouse_dashboard.dart';
import '../../../screens/staff/inventory/staff_inventory_screen.dart';
import '../../../screens/staff/orders/staff_order_list_screen.dart';
import '../../../screens/franchise/franchise_workspace.dart';
import '../../../screens/finance/finance_workspace.dart';
import '../../../screens/shared/profile/profile_screen.dart';
import '../../../screens/shared/notifications/notification_screen.dart';
import '../../../widgets/common/workspace_bottom_bar.dart';
import '../../../widgets/common/workspace_drawer.dart';
import '../../../widgets/common/dashboard_ui.dart';
import '../data/operations_api.dart';
import 'role_workspace.dart';
import 'workspace_ui.dart';
import 'knowledge_screen.dart';
import 'operations_dashboards.dart';
import 'field_reports_screen.dart';
import 'reviews_targets_screen.dart';
import 'returns_screen.dart';
import 'requests_screen.dart';

RoleWorkspace workspaceFor(UserRole? role) => switch (role) {
  UserRole.operationsManager =>
    RoleWorkspace('Operations manager', 'Weekly physical stock checks', [
      WorkspaceAction(
        'Count outlet stock',
        'Compare physical pieces with system stock',
        Icons.inventory,
        (_) => const OutletWork(),
      ),
    ]),
  UserRole.officeSales =>
    RoleWorkspace('Office sales', 'Direct customer orders', [
      WorkspaceAction(
        'Record direct sale',
        'Sell from your assigned outlet',
        Icons.point_of_sale,
        (_) => const OutletWork(office: true),
      ),
    ]),
  UserRole.systemAdministrator => adminWorkspace(),
  UserRole.salesHead => salesHeadWorkspace(),
  UserRole.fieldAgronomist => agronomistWorkspace(),
  UserRole.warehouse => warehouseWorkspace(),
  UserRole.financeDepartment => financeWorkspace(),
  _ => franchiseWorkspace(),
};

class OperationsHubScreen extends StatelessWidget {
  final bool embedded;
  const OperationsHubScreen({super.key, this.embedded = false});
  @override
  Widget build(BuildContext context) {
    final config = workspaceFor(context.watch<AuthProvider>().userRole);
    final body = ListView(
      padding: const EdgeInsets.all(22),
      children: [
        Text(
          config.title,
          style: Theme.of(context).textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w800,
            color: workspaceGreen,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          config.subtitle,
          style: const TextStyle(height: 1.5, color: Color(0xff637269)),
        ),
        const SizedBox(height: 24),
        for (final action in config.actions)
          if (action.title != 'Operations funds' ||
              context.watch<AuthProvider>().user?.outletType == 'own')
            WorkspaceTile(
              title: action.title,
              subtitle: action.subtitle,
              icon: action.icon,
              onTap: () => openWorkspace(context, action.builder(context)),
            ),
      ],
    );
    return embedded
        ? ColoredBox(color: workspaceBackground, child: body)
        : WorkspacePage(title: 'My workspace', child: body);
  }
}

class OperationsShell extends StatefulWidget {
  const OperationsShell({super.key});
  @override
  State<OperationsShell> createState() => _OperationsShellState();
}

class _OperationsShellState extends State<OperationsShell> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  int index = 0;
  Timer? _notificationTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<NotificationProvider?>()?.loadNotifications();
    });
    _notificationTimer = Timer.periodic(const Duration(seconds: 20), (_) async {
      if (!mounted ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      final provider = context.read<NotificationProvider?>();
      if (provider == null) return;
      await provider.loadNotifications(silent: true);
      final alert = provider.takeLatestAlert();
      if (!mounted || alert == null) return;
      NotificationService().show(
        context: context,
        title: alert.title,
        message: alert.message,
        onTap: () => _showTab(3),
      );
    });
  }

  @override
  void dispose() {
    _notificationTimer?.cancel();
    super.dispose();
  }

  void _showTab(int tab) => setState(() => index = tab);

  @override
  Widget build(BuildContext context) {
    final role = context.watch<AuthProvider>().userRole;
    final warehouse = role == UserRole.warehouse;
    final admin = role == UserRole.systemAdministrator;
    final unread = context.watch<NotificationProvider?>()?.unreadCount ?? 0;
    final tabs = [
      const BottomNavigationBarItem(
        icon: Icon(Icons.home_outlined),
        activeIcon: Icon(Icons.home_rounded),
        label: 'Home',
      ),
      BottomNavigationBarItem(
        icon: Icon(
          warehouse
              ? Icons.assignment_outlined
              : admin
              ? Icons.fact_check_outlined
              : Icons.grid_view_outlined,
        ),
        label: warehouse
            ? 'Orders'
            : admin
            ? 'Reviews'
            : 'My work',
      ),
      BottomNavigationBarItem(
        icon: Icon(
          warehouse
              ? Icons.inventory_2_outlined
              : admin
              ? Icons.bar_chart_outlined
              : Icons.menu_book_outlined,
        ),
        label: warehouse
            ? 'Inventory'
            : admin
            ? 'Reports'
            : 'Learn',
      ),
      const BottomNavigationBarItem(
        icon: Icon(Icons.notifications_outlined),
        activeIcon: Icon(Icons.notifications),
        label: 'Alerts',
      ),
      const BottomNavigationBarItem(
        icon: Icon(Icons.person_outline),
        activeIcon: Icon(Icons.person),
        label: 'Profile',
      ),
    ];
    final drawerButton = DrawerButton(
      onPressed: () => _scaffoldKey.currentState?.openDrawer(),
    );
    final workspaceActions = workspaceFor(role).actions;
    final shortcuts = warehouse
        ? [
            WorkspaceDrawerShortcut(
              'Returns',
              Icons.assignment_return_outlined,
              () => openWorkspace(context, const ReturnsScreen()),
            ),
          ]
        : [
            for (final action in workspaceActions)
              if (!admin || action.title != 'Excel reports')
                WorkspaceDrawerShortcut(
                  action.title,
                  action.icon,
                  () => openWorkspace(context, action.builder(context)),
                ),
          ];
    final hasOwnBar =
        index == 3 ||
        (warehouse && (index == 1 || index == 2)) ||
        (admin && index == 2);
    return Scaffold(
      key: _scaffoldKey,
      drawer: WorkspaceDrawer(
        role: switch (role) {
          UserRole.salesHead => 'Sales & Marketing Head',
          _ => role?.displayName ?? 'Farmmantra',
        },
        tabs: tabs,
        activeTab: index,
        onTabSelected: _showTab,
        shortcuts: shortcuts,
      ),
      backgroundColor: workspaceBackground,
      appBar: hasOwnBar
          ? null
          : AppBar(
              title: Text(switch (index) {
                1 => admin ? 'Reviews' : 'My work',
                2 => 'Knowledge',
                4 => 'My profile',
                _ => 'Farmmantra',
              }),
              actions: [
                IconButton(
                  tooltip: 'My workspace',
                  icon: const Icon(Icons.grid_view_rounded),
                  onPressed: () =>
                      openWorkspace(context, const OperationsHubScreen()),
                ),
                IconButton(
                  tooltip: 'Knowledge library',
                  icon: const Icon(Icons.menu_book_outlined),
                  onPressed: () =>
                      openWorkspace(context, const KnowledgeScreen()),
                ),
                IconButton(
                  tooltip: 'Notifications',
                  icon: Badge(
                    isLabelVisible: unread > 0,
                    label: Text(unread > 9 ? '9+' : '$unread'),
                    child: const Icon(Icons.notifications_outlined),
                  ),
                  onPressed: () => _showTab(3),
                ),
              ],
            ),
      body: SafeArea(
        child: switch (index) {
          0 when warehouse => WarehouseDashboard(
            onInventory: () => _showTab(2),
          ),
          0 => OperationsHome(key: ValueKey(role)),
          1 when warehouse => StaffOrderListScreen(leading: drawerButton),
          1 when admin => DashboardScaffold(
            children: [
              DashboardLink(
                icon: Icons.fact_check_outlined,
                title: 'Order approvals',
                onTap: () => openWorkspace(context, const OrderReviewsScreen()),
              ),
              DashboardLink(
                icon: Icons.approval_outlined,
                title: 'Funds & travel approvals',
                onTap: () => openWorkspace(context, const RequestsScreen()),
              ),
              DashboardLink(
                icon: Icons.assignment_return_outlined,
                title: 'Goods returns',
                onTap: () => openWorkspace(context, const ReturnsScreen()),
              ),
            ],
          ),
          1 => const OperationsHubScreen(embedded: true),
          2 when warehouse => StaffInventoryScreen(leading: drawerButton),
          2 when admin => ExportReportsScreen(leading: drawerButton),
          2 => const KnowledgeScreen(embedded: true),
          3 => NotificationScreen(leading: drawerButton),
          _ => const ProfileScreen(showAppBar: false),
        },
      ),
      bottomNavigationBar: WorkspaceBottomBar(
        currentIndex: index,
        onTap: _showTab,
        items: tabs,
      ),
    );
  }
}

class OperationsHome extends StatefulWidget {
  final bool compact;
  const OperationsHome({super.key, this.compact = false});
  @override
  State<OperationsHome> createState() => _OperationsHomeState();
}

class _OperationsHomeState extends State<OperationsHome> {
  late OperationsApi api;
  Map<String, dynamic>? data;
  String? error;
  bool busy = false;
  Timer? timer;
  int? queuedCounts;
  @override
  void initState() {
    super.initState();
    api = operationsApi(context);
    load();
    timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        load();
      }
    });
  }

  Future<void> load() async {
    if (busy) return;
    busy = true;
    try {
      final user = context.read<AuthProvider>().user;
      if (user?.role == UserRole.operationsManager) {
        try {
          final pending = await CountOutbox.pendingCount(api, user!.id);
          if (mounted) setState(() => queuedCounts = pending);
        } catch (_) {
          // Local outbox storage can be unavailable while the API still works.
        }
      }
      if (!mounted) return;
      final r = await api.get('operations/dashboard');
      if (mounted) {
        setState(() {
          data = Map<String, dynamic>.from(r['data']);
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = operationError(e));
    } finally {
      busy = false;
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    api.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final role = user?.role;
    if (role == UserRole.systemAdministrator) {
      return AdminDashboard(summary: data, onRefresh: load, error: error);
    }
    if (role == UserRole.salesHead ||
        role == UserRole.fieldAgronomist ||
        role == UserRole.operationsManager ||
        role == UserRole.officeSales) {
      return RoleOperationsDashboard(
        role: role!,
        name: user?.name,
        summary: data,
        error: error,
        queuedCounts: queuedCounts,
        onRefresh: load,
        onSync: () async {
          if (user == null) return;
          try {
            await CountOutbox.flush(api, user.id);
          } catch (error) {
            if (context.mounted) showOperationError(context, error);
          }
          if (mounted) await load();
        },
      );
    }
    final config = workspaceFor(role);
    final metrics = <String, dynamic>{
      if (data?['payments_month'] != null)
        'Payments this month': data?['payments_month'],
      if (data?['payments_today'] != null)
        'Today’s payments': data?['payments_today'],
      if (data?['overdue_amount'] != null)
        'Overdue over 15 days': data?['overdue_amount'],
      if (role == UserRole.franchisePartner)
        'Stock value': data?['stock_value'],
      if (role == UserRole.franchisePartner)
        'Monthly margin': data?['monthly_margin'],
      if (role == UserRole.franchisePartner)
        'Outstanding': data?['outstanding'],
      if (role == UserRole.franchisePartner)
        'Sales this month': data?['monthly_sales'],
      if (role == UserRole.financeDepartment ||
          role == UserRole.systemAdministrator)
        'Monthly expenses': data?['monthly_expenses'],
      if (role == UserRole.financeDepartment ||
          role == UserRole.systemAdministrator)
        'Monthly budget': data?['monthly_budget'],
    };
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!widget.compact)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: workspaceGreen,
              borderRadius: BorderRadius.circular(26),
              image: const DecorationImage(
                image: AssetImage('assets/images/farmmantra-fields.png'),
                fit: BoxFit.cover,
                opacity: .16,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  config.title.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 11,
                    letterSpacing: 1.6,
                    color: Color(0xffd0e8b8),
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  data?['greeting'] ??
                      'Welcome, ${context.watch<AuthProvider>().user?.name ?? 'there'}',
                  style: const TextStyle(
                    fontSize: 28,
                    height: 1.15,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _heroCount('Order reviews', data?['pending_order_reviews']),
                    _heroCount('Requests', data?['pending_requests']),
                  ],
                ),
              ],
            ),
          ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Card(
              elevation: 0,
              child: ListTile(
                title: Text(error!),
                subtitle: Text(
                  data == null
                      ? 'No data loaded yet.'
                      : 'Showing the last loaded records.',
                ),
                trailing: IconButton(
                  tooltip: 'Retry',
                  onPressed: load,
                  icon: const Icon(Icons.refresh),
                ),
              ),
            ),
          ),
        for (final total in data?['activity_totals'] ?? [])
          ListTile(
            title: Text('${total['period']} · field activity'),
            subtitle: Text(
              '${total['verified']} of ${total['planned']} planned activities verified · ${total['retail_verified']} of ${total['retail_planned']} retailer visits',
            ),
          ),
        for (final plan in data?['field_progress'] ?? [])
          ListTile(
            title: Text(plan['title']),
            subtitle: Text(
              [
                plan['period'],
                plan['activity'],
                plan['status'],
              ].whereType<String>().join(' · '),
            ),
          ),
        for (final order in data?['pending_invoices'] ?? [])
          ListTile(
            title: Text('EFRIS invoice due · ${order['order_number']}'),
            trailing: const Icon(Icons.receipt_long),
            onTap: () async {
              String reference = '';
              final result = await showDialog<String>(
                context: context,
                builder: (dialog) => AlertDialog(
                  title: const Text('Record issued EFRIS invoice'),
                  content: TextField(
                    maxLength: 100,
                    onChanged: (v) => reference = v,
                    decoration: const InputDecoration(
                      labelText: 'Invoice reference',
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialog),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(dialog, reference.trim()),
                      child: const Text('Save'),
                    ),
                  ],
                ),
              );
              if (result == null || result.isEmpty || !mounted) return;
              try {
                await api.post('operations/invoices/${order['id']}', {
                  'reference': result,
                });
                await load();
              } catch (e) {
                if (mounted) setState(() => error = operationError(e));
              }
            },
          ),
        if ((data?['top_customers'] as List?)?.isNotEmpty == true)
          ExpansionTile(
            title: const Text('Top customers by sales'),
            children: [
              for (final row in data!['top_customers'])
                ListTile(
                  title: Text(row['name']),
                  trailing: Text(Formatters.currency(row['total'])),
                ),
            ],
          ),
        if (metrics.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: LayoutBuilder(
              builder: (context, c) => Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final metric in metrics.entries)
                    Container(
                      width: (c.maxWidth - 12) / 2,
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            metric.key,
                            style: const TextStyle(
                              color: Color(0xff637269),
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            metric.value == null
                                ? '—'
                                : Formatters.currency(metric.value),
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: workspaceGreen,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        if (data?['budget_used_percentage'] != null)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Text('Budget used: ${data!['budget_used_percentage']}%'),
          ),
        if (data?['achievements'] is Map &&
            (data!['achievements'] as Map).isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Card(
              elevation: 0,
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Sales achievements',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: workspaceGreen,
                      ),
                    ),
                    for (final period in ['weekly', 'monthly', 'yearly'])
                      Padding(
                        padding: const EdgeInsets.only(top: 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${period == 'yearly'
                                  ? 'Year to date'
                                  : period == 'monthly'
                                  ? 'This month'
                                  : 'This week'} · ${data!['achievements'][period]?['percentage'] == null ? 'No target set' : '${data!['achievements'][period]['percentage']}%'}',
                            ),
                            const SizedBox(height: 6),
                            LinearProgressIndicator(
                              value:
                                  ((double.tryParse(
                                                '${data!['achievements'][period]?['percentage']}',
                                              ) ??
                                              0) /
                                          100)
                                      .clamp(0, 1),
                              minHeight: 6,
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: 24),
        Text(
          'Your next action',
          style: Theme.of(
            context,
          ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 14),
        for (final action in config.actions.take(widget.compact ? 3 : 4))
          WorkspaceTile(
            title: action.title,
            subtitle: action.subtitle,
            icon: action.icon,
            onTap: () => openWorkspace(context, action.builder(context)),
          ),
        if ((data?['overdue_orders'] as List?)?.isNotEmpty ?? false) ...[
          const SizedBox(height: 14),
          const Text(
            'Payment attention',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          for (final r in (data!['overdue_orders'] as List))
            Card(
              elevation: 0,
              child: ListTile(
                leading: const Icon(Icons.schedule, color: Color(0xffa66a22)),
                title: Text(
                  '${r['number']} · ${Formatters.currency(r['amount'])}',
                ),
                subtitle: Text(
                  'Stock received ${r['days']} days ago · Due ${r['due_at']}',
                ),
              ),
            ),
        ],
        TextButton.icon(
          onPressed: () => openWorkspace(context, const OperationsHubScreen()),
          icon: const Icon(Icons.grid_view_outlined),
          label: const Text('Open all workspace tools'),
        ),
        if (data != null)
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 12),
            child: Text(
              'Updated ${Formatters.dateTime(data!['updated_at'])} · live business records',
              style: const TextStyle(fontSize: 11, color: Color(0xff637269)),
            ),
          ),
      ],
    );
    return widget.compact
        ? body
        : RefreshIndicator(
            onRefresh: load,
            child: ListView(
              padding: const EdgeInsets.all(20),
              physics: const AlwaysScrollableScrollPhysics(),
              children: [body],
            ),
          );
  }

  Widget _heroCount(String label, dynamic count) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .1),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(
      '${count ?? '—'}  $label',
      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
    ),
  );
}

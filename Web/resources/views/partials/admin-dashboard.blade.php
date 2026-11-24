@php
    $metrics = $dashboard['summary'] ?? [];
    $pipeline = [
        ['label' => 'Order review', 'count' => $metrics['pending_order_reviews'], 'unit' => 'orders', 'tone' => 'green', 'action' => 'Review', 'url' => route('web.workspace', ['tab' => 'orders'])],
        ['label' => 'Dispatch', 'count' => $metrics['ready_to_dispatch'], 'unit' => 'orders', 'tone' => 'blue', 'action' => 'View', 'url' => route('web.staff.orders', ['ready' => 1])],
        ['label' => 'Goods returns', 'count' => $metrics['pending_returns'], 'unit' => 'returns', 'tone' => 'amber', 'action' => 'View', 'url' => route('web.workspace', ['tab' => 'returns'])],
    ];
    $openWork = array_sum(array_column($pipeline, 'count'));
    $budgetUsed = $metrics['budget_used_percentage'];
    $expensesUrl = route('web.workspace', ['tab' => 'requests']);
    $paymentTrend = $dashboard['payments_trend'];
    $paymentHigh = max(1, $paymentTrend->max());
    $paymentPoints = $paymentTrend
        ->map(fn ($amount, $index) => round($index / max(1, $paymentTrend->count() - 1) * 252, 2).','.round(42 - $amount / $paymentHigh * 37, 2))
        ->implode(' ');
    $statCards = [
        ['label' => 'Payments today', 'value' => $metrics['payments_today'], 'money' => true, 'icon' => 'fa-credit-card', 'tone' => 'green', 'url' => route('web.admin.payments')],
        ['label' => 'Payments this month', 'value' => $metrics['payments_month'], 'money' => true, 'icon' => 'fa-chart-simple', 'tone' => 'blue', 'url' => route('web.admin.payments'), 'trend' => true],
        ['label' => 'Overdue > 15 days', 'value' => $metrics['overdue_receivables'], 'money' => true, 'icon' => 'fa-circle-exclamation', 'tone' => 'amber', 'url' => route('web.workspace.export', ['report' => 'outstanding'])],
        ['label' => 'Pending EFRIS invoices', 'value' => $metrics['pending_invoices'], 'icon' => 'fa-file-invoice', 'tone' => 'violet', 'url' => route('web.workspace', ['tab' => 'invoices']).'#pending-efris-invoices'],
        ['label' => 'Sales this month', 'value' => $metrics['total_sales_this_month'], 'money' => true, 'icon' => 'fa-cart-shopping', 'tone' => 'green', 'url' => route('web.admin.reports')],
        ['label' => 'Active franchises', 'value' => $metrics['active_franchises'], 'icon' => 'fa-store', 'tone' => 'blue', 'url' => route('web.admin.franchises')],
        ['label' => 'Pending orders', 'value' => $metrics['pending_orders'], 'icon' => 'fa-box', 'tone' => 'rose', 'url' => route('web.admin.orders', ['status' => 'pending'])],
        ['label' => 'Outstanding receivables', 'value' => $metrics['total_outstanding'], 'money' => true, 'icon' => 'fa-coins', 'tone' => 'violet', 'url' => route('web.accounts.statements')],
    ];
    $reports = [
        ['label' => 'Central stock', 'icon' => 'fa-cubes-stacked', 'url' => route('web.reports.stock', ['scope' => 'company'])],
        ['label' => 'Franchise ageing', 'icon' => 'fa-calendar-days', 'url' => route('web.workspace.export', ['report' => 'outstanding'])],
        ['label' => 'Combined sales', 'icon' => 'fa-chart-simple', 'url' => route('web.workspace.export', ['report' => 'sales'])],
    ];
@endphp

<div class="fm-admin-dashboard">
    <div class="fm-admin-welcome">
        <div>
            <h2>Admin dashboard</h2>
            <p>Welcome back, {{ auth()->user()->name }}</p>
        </div>
        <div class="fm-admin-welcome-actions">
            <a class="fm-admin-button" href="{{ route('web.admin.reports') }}"><i class="fas fa-chart-simple" aria-hidden="true"></i> View reports</a>
            <a class="fm-admin-button fm-admin-button-primary" href="{{ route('web.admin.franchises') }}"><i class="fas fa-store" aria-hidden="true"></i> Manage franchises</a>
        </div>
    </div>

    <section aria-labelledby="admin-payments-heading">
        <h3 class="fm-admin-section-title" id="admin-payments-heading">Payments and receivables</h3>
        <div class="fm-admin-stats">
            @foreach($statCards as $stat)
                <a class="fm-admin-stat fm-admin-{{ $stat['tone'] }}" href="{{ $stat['url'] }}">
                    <i class="fas {{ $stat['icon'] }}" aria-hidden="true"></i>
                    <span class="fm-admin-stat-content">
                        <span>{{ $stat['label'] }}</span>
                        <strong>@if($stat['money'] ?? false)<small>UGX</small> @endif{{ number_format($stat['value']) }}</strong>
                    </span>
                    @if(($stat['trend'] ?? false) && $paymentTrend->count() > 1 && $paymentTrend->max() > 0)
                        <svg viewBox="0 0 252 44" preserveAspectRatio="none" class="fm-admin-sparkline" aria-hidden="true" focusable="false">
                            <polygon points="0,44 {{ $paymentPoints }} 252,44" fill="currentColor" opacity=".12"/>
                            <polyline points="{{ $paymentPoints }}" stroke="currentColor" stroke-width="2" stroke-linejoin="round" stroke-linecap="round" fill="none" vector-effect="non-scaling-stroke"/>
                        </svg>
                    @endif
                </a>
            @endforeach
        </div>
    </section>

    <div class="fm-admin-charts">
        <section class="fm-admin-panel" aria-labelledby="admin-operations-heading">
            <h3 id="admin-operations-heading">Operations pipeline</h3>
            <div class="fm-admin-pipeline">
                @foreach($pipeline as $stage)
                    @php($share = $openWork > 0 ? round($stage['count'] / $openWork * 100, 1) : 0)
                    <a class="fm-admin-stage fm-admin-{{ $stage['tone'] }}" href="{{ $stage['url'] }}">
                        <span class="fm-admin-ring" style="--ring-value:{{ $share }}%">
                            <span class="fm-admin-ring-center">
                                <strong>{{ number_format($stage['count']) }}</strong>
                                <span>{{ $stage['unit'] }}</span>
                            </span>
                        </span>
                        <span class="fm-admin-stage-label">{{ $stage['label'] }}</span>
                        <span class="fm-admin-button fm-admin-button-primary">{{ $stage['action'] }} {{ $stage['count'] }} <i class="fas fa-arrow-right" aria-hidden="true"></i></span>
                    </a>
                @endforeach
            </div>
        </section>
        <section class="fm-admin-panel fm-admin-budget" aria-labelledby="admin-budget-heading">
            <h3 id="admin-budget-heading">Budget vs actual</h3>
            <div class="fm-admin-ring fm-admin-ring-large fm-admin-green" style="--ring-value:{{ min(100, $budgetUsed ?? 0) }}%">
                <div class="fm-admin-ring-center">
                    <strong>{{ $budgetUsed === null ? '—' : $budgetUsed.'%' }}</strong>
                    @if($budgetUsed === null)<span>No budget set</span>@endif
                    <a class="fm-admin-button fm-admin-budget-link" href="{{ $expensesUrl }}">View expenses <i class="fas fa-arrow-right" aria-hidden="true"></i></a>
                </div>
            </div>
            <dl class="fm-admin-budget-totals">
                <div><i class="fas fa-wallet" aria-hidden="true"></i><dt>Monthly expenses</dt><dd>UGX {{ number_format($metrics['monthly_expenses']) }}</dd></div>
                <div><i class="fas fa-bullseye" aria-hidden="true"></i><dt>Monthly budget</dt><dd>UGX {{ number_format($metrics['monthly_budget']) }}</dd></div>
            </dl>
        </section>
    </div>

    <section class="fm-admin-panel fm-admin-reports" aria-labelledby="admin-reports-heading">
        <h3 id="admin-reports-heading">Reports</h3>
        @foreach($reports as $report)
            <a href="{{ $report['url'] }}"><i class="fas {{ $report['icon'] }}" aria-hidden="true"></i><span>{{ $report['label'] }}</span><i class="fas fa-arrow-right" aria-hidden="true"></i></a>
        @endforeach
    </section>

    <div class="fm-overview">
        <section class="card-full">
            <div class="card-header"><h3>Sales overview</h3><span class="badge badge-success">Last 30 days</span></div>
            <div class="card-body">
                @if(count($dashboard['sales_trend'] ?? []))
                    <div class="fm-chart"><canvas id="salesTrendChart" aria-label="Daily sales in Ugandan shillings" role="img"></canvas></div>
                @else
                    <p>No sales recorded in the last 30 days.</p>
                @endif
            </div>
        </section>
        <section class="card-full">
            <div class="card-header"><h3>Stock and dispatch</h3></div>
            <div class="fm-priority">
                <a href="{{ route('web.staff.orders', ['overdue' => 1]) }}"><span class="icon"><i class="fas fa-truck-fast" aria-hidden="true"></i></span><div><strong>Past the dispatch target</strong></div><b>{{ $metrics['overdue_dispatch_orders'] }} →</b></a>
                <a href="{{ route('web.staff.inventory') }}"><span class="icon rose"><i class="fas fa-cubes-stacked" aria-hidden="true"></i></span><div><strong>Low stock products</strong></div><b>{{ $metrics['low_stock_products'] }} →</b></a>
                <a href="{{ route('web.reports.stock') }}"><span class="icon green"><i class="fas fa-warehouse" aria-hidden="true"></i></span><div><strong>Central warehouse value</strong></div><b>UGX {{ number_format($metrics['total_inventory_value']) }} →</b></a>
            </div>
        </section>
    </div>

    <section class="card-full">
        <div class="card-header"><h3>Recent orders</h3><a class="fm-admin-button" href="{{ route('web.admin.orders') }}">View all orders <i class="fas fa-arrow-right" aria-hidden="true"></i></a></div>
        <div class="fm-table-wrap">
            <table class="fm-orders">
                <thead><tr><th scope="col">Order reference</th><th scope="col">Franchise partner</th><th scope="col">Date</th><th scope="col">Order value</th><th scope="col">Status</th></tr></thead>
                <tbody>
                    @forelse($dashboard['recent_orders'] ?? [] as $order)
                        <tr>
                            <td><a class="fm-admin-order-link" href="{{ route('web.admin.orders', ['search' => $order->order_number]) }}">{{ $order->order_number }}</a></td>
                            <td><div class="fm-franchise"><span class="fm-avatar">{{ strtoupper(substr($order->franchise?->name ?? 'FM', 0, 2)) }}</span><div>{{ $order->franchise?->name ?? 'Franchise' }}<small>{{ $order->franchise?->code }}</small></div></div></td>
                            <td>{{ $order->created_at->format('d M Y') }}</td>
                            <td>UGX {{ number_format($order->total_amount) }}</td>
                            <td><span class="fm-status {{ $order->status }}">{{ ucwords(str_replace('_', ' ', $order->status)) }}</span></td>
                        </tr>
                    @empty
                        <tr><td colspan="5">No orders yet.</td></tr>
                    @endforelse
                </tbody>
            </table>
        </div>
    </section>

    <section class="card-full">
        <div class="card-header"><h3>Franchise performance</h3><span>{{ now()->format('F Y') }}</span></div>
        <div class="fm-table-wrap">
            <table class="fm-orders">
                <thead><tr><th scope="col">Franchise</th><th scope="col">Orders</th><th scope="col">Sales</th><th scope="col">Sales value</th></tr></thead>
                <tbody>
                    @forelse($dashboard['franchise_performance'] ?? [] as $franchise)
                        <tr><td>{{ $franchise->name }}</td><td>{{ $franchise->total_orders }}</td><td>{{ $franchise->total_sales_count }}</td><td>UGX {{ number_format($franchise->total_sales_value ?? 0) }}</td></tr>
                    @empty
                        <tr><td colspan="4">No franchise activity yet.</td></tr>
                    @endforelse
                </tbody>
            </table>
        </div>
    </section>
</div>

@php
    $metrics = $dashboard['summary'] ?? [];
    $pipeline = [
        ['label' => 'Order review', 'count' => $metrics['pending_order_reviews'], 'icon' => 'fa-clipboard-list', 'tone' => 'lime', 'url' => route('web.workspace', ['tab' => 'orders'])],
        ['label' => 'Dispatch', 'count' => $metrics['ready_to_dispatch'], 'icon' => 'fa-truck', 'tone' => 'green', 'url' => route('web.staff.orders', ['ready' => 1])],
        ['label' => 'Goods returns', 'count' => $metrics['pending_returns'], 'icon' => 'fa-rotate-left', 'tone' => 'blue', 'url' => route('web.workspace', ['tab' => 'returns'])],
    ];
    $budgetUsed = $metrics['budget_used_percentage'];
    $animateBudget = $budgetUsed > 0 && $budgetUsed < 100;
    $expensesUrl = route('web.workspace', ['tab' => 'requests']);
    $paymentTrend = $dashboard['payments_trend'];
    $paymentHigh = max(1, $paymentTrend->max());
    $paymentPoints = $paymentTrend
        ->map(fn ($amount, $index) => round($index / max(1, $paymentTrend->count() - 1) * 252, 2).','.round(42 - $amount / $paymentHigh * 37, 2))
        ->implode(' ');
    $statCards = [
        ['label' => 'Monthly sales', 'value' => $metrics['total_sales_this_month'], 'money' => true, 'icon' => 'fa-coins', 'tone' => 'green', 'url' => route('web.admin.reports')],
        ['label' => 'Active franchises', 'value' => $metrics['active_franchises'], 'icon' => 'fa-store', 'tone' => 'blue', 'url' => route('web.admin.franchises')],
        ['label' => 'Pending orders', 'value' => $metrics['pending_orders'], 'icon' => 'fa-box', 'tone' => 'amber', 'url' => route('web.admin.orders', ['status' => 'pending'])],
        ['label' => 'Outstanding receivables', 'value' => $metrics['total_outstanding'], 'money' => true, 'icon' => 'fa-hand-holding-dollar', 'tone' => 'teal', 'url' => route('web.accounts.statements')],
        ['label' => 'Payments today', 'value' => $metrics['payments_today'], 'money' => true, 'icon' => 'fa-credit-card', 'tone' => 'lime', 'url' => route('web.admin.payments')],
        ['label' => 'Payments this month', 'value' => $metrics['payments_month'], 'money' => true, 'icon' => 'fa-calendar-days', 'tone' => 'blue', 'url' => route('web.admin.payments'), 'trend' => true],
        ['label' => 'Overdue > 15 days', 'value' => $metrics['overdue_receivables'], 'money' => true, 'icon' => 'fa-circle-exclamation', 'tone' => 'amber', 'url' => route('web.workspace.export', ['report' => 'outstanding'])],
        ['label' => 'Pending EFRIS invoices', 'value' => $metrics['pending_invoices'], 'icon' => 'fa-file-invoice', 'tone' => 'teal', 'url' => route('web.workspace', ['tab' => 'invoices']).'#pending-efris-invoices'],
    ];
    $reports = [
        ['label' => 'Central stock', 'icon' => 'fa-cubes-stacked', 'url' => route('web.reports.stock', ['scope' => 'company'])],
        ['label' => 'Franchise ageing', 'icon' => 'fa-calendar-days', 'url' => route('web.workspace.export', ['report' => 'outstanding'])],
        ['label' => 'Combined sales', 'icon' => 'fa-chart-simple', 'url' => route('web.workspace.export', ['report' => 'sales'])],
    ];
    $formatMoney = static fn ($amount) => 'UGX '.match (true) {
        abs((float) $amount) >= 1000000000 => number_format($amount / 1000000000, 1).'B',
        abs((float) $amount) >= 1000000 => number_format($amount / 1000000, 1).'M',
        default => number_format($amount),
    };
    $alerts = [
        'low-stock' => ['label' => 'Low-stock products', 'value' => $metrics['low_stock_products'], 'group' => 'warehouse', 'severity' => 3, 'url' => route('web.staff.inventory')],
        'overdue-dispatch' => ['label' => 'Overdue dispatches', 'value' => $metrics['overdue_dispatch_orders'], 'group' => 'warehouse', 'severity' => 3, 'url' => route('web.staff.orders', ['overdue' => 1])],
        'overdue-payment' => ['label' => 'Receivables overdue by more than 15 days', 'value' => $metrics['overdue_receivables'], 'money' => true, 'group' => 'finance franchise', 'severity' => 3, 'url' => route('web.workspace.export', ['report' => 'outstanding'])],
        'efris' => ['label' => 'EFRIS invoices due', 'value' => $metrics['pending_invoices'], 'group' => 'finance', 'severity' => 2, 'url' => route('web.workspace', ['tab' => 'invoices']).'#pending-efris-invoices'],
    ];
@endphp

<div class="fm-admin-dashboard" data-admin-dashboard="{{ auth()->id() }}">
    <div class="fm-admin-welcome">
        <h2>Overview</h2>
        <div class="fm-admin-welcome-actions">
            <a class="fm-admin-button" href="{{ route('web.admin.reports') }}"><i class="fas fa-chart-simple" aria-hidden="true"></i> View reports</a>
            <a class="fm-admin-button fm-admin-button-primary" href="{{ route('web.admin.franchises') }}"><i class="fas fa-store" aria-hidden="true"></i> Manage franchises</a>
        </div>
    </div>

    <section aria-label="Payments and receivables">
        <div class="fm-admin-stats">
            @foreach($statCards as $stat)
                <a class="fm-admin-stat fm-admin-{{ $stat['tone'] }}" href="{{ $stat['url'] }}">
                    <i class="fas {{ $stat['icon'] }}" aria-hidden="true"></i>
                    <span class="fm-admin-stat-content">
                        <span>{{ $stat['label'] }}</span>
                        <strong @if($stat['money'] ?? false) title="UGX {{ number_format($stat['value']) }}" @endif>{{ ($stat['money'] ?? false) ? $formatMoney($stat['value']) : number_format($stat['value']) }}</strong>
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
                    <a class="fm-admin-stage fm-admin-{{ $stage['tone'] }}" href="{{ $stage['url'] }}">
                        <span class="fm-admin-stage-icon"><i class="fas {{ $stage['icon'] }}" aria-hidden="true"></i></span>
                        <span class="fm-admin-stage-label">{{ $stage['label'] }}</span>
                        <strong>{{ number_format($stage['count']) }}</strong>
                    </a>
                @endforeach
            </div>
        </section>
        <section class="fm-admin-panel fm-admin-budget" aria-labelledby="admin-budget-heading">
            <div class="fm-admin-panel-heading">
                <h3 id="admin-budget-heading">Budget vs actual</h3>
                @if($animateBudget)
                    <button class="fm-admin-icon-button fm-admin-ring-toggle" type="button" data-admin-pause-ring aria-label="Pause budget animation" title="Pause budget animation">
                        <i class="fas fa-pause" aria-hidden="true"></i>
                    </button>
                @endif
            </div>
            <div class="fm-admin-budget-body">
                <div class="fm-admin-ring {{ $animateBudget ? 'fm-admin-ring-spinning' : '' }}" style="--ring-value:{{ min(100, max(0, $budgetUsed ?? 0)) }}%">
                    <div class="fm-admin-ring-center">
                        <strong>{{ $budgetUsed === null ? '—' : $budgetUsed.'%' }}</strong>
                        @if($budgetUsed === null)<span>No budget set</span>@endif
                    </div>
                </div>
                <div class="fm-admin-budget-detail">
                    <dl class="fm-admin-budget-totals">
                        <div><dt>Expenses</dt><dd title="UGX {{ number_format($metrics['monthly_expenses']) }}">{{ $formatMoney($metrics['monthly_expenses']) }}</dd></div>
                        <div><dt>Budget</dt><dd title="UGX {{ number_format($metrics['monthly_budget']) }}">{{ $formatMoney($metrics['monthly_budget']) }}</dd></div>
                    </dl>
                    <a class="fm-admin-button fm-admin-button-primary" href="{{ $expensesUrl }}">View expenses <i class="fas fa-chevron-right" aria-hidden="true"></i></a>
                </div>
            </div>
        </section>
    </div>

    <div class="fm-admin-followups">
        <section class="fm-admin-panel" aria-labelledby="admin-alert-heading">
            <h3 id="admin-alert-heading">Priority alerts</h3>
            <div class="fm-admin-filters">
                <label class="fm-admin-sort">
                    <i class="fas fa-arrow-down-wide-short" aria-hidden="true"></i>
                    <select data-admin-sort aria-label="Sort priority alerts">
                        <option value="severity">Severity</option>
                        <option value="newest">Newest</option>
                    </select>
                </label>
                <div class="fm-admin-chip-viewport" data-admin-chip-viewport>
                    <div class="fm-admin-chip-track" aria-label="Filter priority alerts" data-admin-chips>
                        @foreach(['all' => 'All alerts', 'unacknowledged' => 'Needs attention', 'warehouse' => 'Warehouse', 'finance' => 'Finance', 'franchise' => 'Franchise', 'acknowledged' => 'Acknowledged'] as $key => $label)
                            <button class="fm-admin-chip" type="button" data-admin-filter="{{ $key }}" aria-pressed="{{ $key === 'all' ? 'true' : 'false' }}">{{ $label }}</button>
                        @endforeach
                    </div>
                </div>
                <button class="fm-admin-icon-button" type="button" data-admin-scroll-chips aria-label="Show more alert filters" title="Show more alert filters"><i class="fas fa-chevron-right" aria-hidden="true"></i></button>
            </div>
            <ul class="fm-admin-alerts" data-admin-alert-list>
                @foreach($alerts as $key => $alert)
                    @continue($alert['value'] <= 0)
                    @php
                        $metadata = $dashboard['priority_alerts'][$key] ?? [];
                        $revision = $metadata['revision'] ?? (string) $alert['value'];
                    @endphp
                    <li class="fm-admin-alert" data-admin-alert="{{ $key }}" data-revision="{{ $revision }}" data-severity="{{ $alert['severity'] }}" data-group="{{ $alert['group'] }}" data-latest="{{ $metadata['latest_at'] ?? '' }}">
                        <span class="fm-admin-alert-icon"><i class="fas {{ $alert['severity'] === 3 ? 'fa-triangle-exclamation' : 'fa-clock' }}" aria-hidden="true"></i></span>
                        <div class="fm-admin-alert-detail">
                            <strong>{{ $alert['label'] }}</strong>
                            <span>{{ ($alert['money'] ?? false) ? $formatMoney($alert['value']) : number_format($alert['value']) }}</span>
                        </div>
                        <button class="fm-admin-icon-button fm-admin-ack" type="button" data-admin-ack aria-label="Acknowledge {{ strtolower($alert['label']) }}" title="Acknowledge alert"><i class="fas fa-check" aria-hidden="true"></i></button>
                        <a class="fm-admin-button" href="{{ $alert['url'] }}">Take action <i class="fas fa-chevron-right" aria-hidden="true"></i></a>
                    </li>
                @endforeach
            </ul>
            <p class="fm-admin-empty" data-admin-alert-empty @if(collect($alerts)->contains(fn ($alert) => $alert['value'] > 0)) hidden @endif>No alerts match this filter.</p>
        </section>
        <section class="fm-admin-panel" aria-labelledby="admin-reports-heading">
            <h3 id="admin-reports-heading">Reports</h3>
            <nav class="fm-admin-reports" aria-label="Dashboard reports">
                @foreach($reports as $report)
                    <a href="{{ $report['url'] }}"><i class="fas {{ $report['icon'] }}" aria-hidden="true"></i><span>{{ $report['label'] }}</span><i class="fas fa-chevron-right" aria-hidden="true"></i></a>
                @endforeach
            </nav>
            <div class="fm-admin-sales">
                <div class="fm-admin-panel-heading">
                    <h4>Chronological sales</h4>
                    <span>Last 30 days</span>
                </div>
                @if(count($dashboard['sales_trend'] ?? []))
                    <div class="fm-chart"><canvas id="salesTrendChart" aria-label="Daily sales in Ugandan shillings" role="img"></canvas></div>
                @else
                    <p class="fm-admin-empty">No sales recorded in the last 30 days.</p>
                @endif
            </div>
            <a class="fm-admin-stock" href="{{ route('web.reports.stock') }}">Central warehouse value <strong>UGX {{ number_format($metrics['total_inventory_value']) }}</strong><i class="fas fa-chevron-right" aria-hidden="true"></i></a>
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

<?php

namespace App\Http\Controllers\Api\Operations;

use App\Http\Controllers\Controller;
use App\Models\Category;
use App\Models\Customer;
use App\Models\District;
use App\Models\FieldZone;
use App\Models\Franchise;
use App\Models\FranchiseInventory;
use App\Models\GoodsReturn;
use App\Models\OperationRequest;
use App\Models\Order;
use App\Models\PaymentSubmission;
use App\Models\Product;
use App\Models\Region;
use App\Models\Role;
use App\Models\Sale;
use App\Models\SalesTarget;
use App\Models\StockMovement;
use App\Models\User;
use App\Services\LedgerService;
use App\Services\ReviewService;
use App\Services\TargetProgressService;
use App\Services\WarehouseReceiptService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Illuminate\Validation\Rule;

class WorkspaceController extends Controller
{
    public function officeStock(Request $request): JsonResponse
    {
        abort_unless($request->user()->franchise_id, 422, 'Ask admin to assign the office sales outlet.');

        return response()->json(['data' => FranchiseInventory::where('franchise_id', $request->user()->franchise_id)
            ->join('products', 'products.id', '=', 'franchise_inventories.product_id')->where('products.is_active', true)
            ->when(! $request->boolean('all'), fn ($query) => $query->where('quantity', '>', 0))
            ->get(['product_id', 'products.name', 'sku', 'quantity', 'reorder_level', 'farmer_price', 'selling_price'])]);
    }

    public function invoice(Request $request, Order $order): JsonResponse
    {
        abort_unless($request->user()->isFinance() || $request->user()->isAdmin(), 403);
        $reference = $request->validate(['reference' => 'required|string|max:100|unique:orders,efris_reference'])['reference'];
        abort_unless(Order::whereKey($order->id)->whereNotNull('closed_at')->whereNull('efris_reference')->update(['efris_reference' => $reference]), 409);

        return response()->json(['saved' => true]);
    }

    public function dashboard(Request $request): JsonResponse
    {
        $actor = $request->user();
        $greeting = 'Good '.(now()->hour < 12 ? 'morning' : (now()->hour < 17 ? 'afternoon' : 'evening')).', '.$actor->name;
        $meta = ['greeting' => $greeting, 'updated_at' => now()->toIso8601String()];
        if ($actor->role?->name === 'Operations Manager') {
            return response()->json(['data' => [...$meta, ...$this->physicalStockSummary()]]);
        }
        if ($actor->role?->name === 'Office Sales') {
            return response()->json(['data' => [...$meta, ...$this->officeSummary($actor)]]);
        }
        $franchiseId = $actor->isFranchisePartner() ? ($actor->franchise_id ?? -1) : null;
        $creditPosition = $actor->isFranchisePartner() && $actor->franchise ? LedgerService::creditPosition($actor->franchise) : null;
        $orders = Order::query()->when($franchiseId, fn ($q) => $q->where('franchise_id', $franchiseId));
        if ($actor->isAgronomist()) {
            $orders->whereRaw('1=0');
        }
        $unpaid = (clone $orders)->whereNotNull('received_at')->whereRaw('COALESCE(received_amount, total_amount) > amount_paid');
        $due = (clone $unpaid)->where('received_at', '<=', now()->subDays(15))->get(['id', 'order_number', 'franchise_id', 'total_amount', 'amount_paid', 'received_amount', 'received_at']);
        $oldestOutstanding = $actor->isFranchisePartner() ? (clone $unpaid)->min('received_at') : null;
        $startOfMonth = now()->startOfMonth();
        $monthlyRequests = OperationRequest::where('entry_date', '>=', $startOfMonth->toDateString())
            ->where('entry_date', '<', $startOfMonth->copy()->addMonth()->toDateString());
        $expenses = (clone $monthlyRequests)->where('type', 'expense')->where('status', 'approved');
        $budget = (clone $monthlyRequests)->where('type', 'budget')->sum('amount');
        if (! $actor->isAdmin() && ! $actor->isFinance()) {
            $expenses->where('user_id', $actor->id);
            $budget = null;
        }
        $spent = (float) $expenses->sum('amount');
        $sales = Sale::query()->when($franchiseId, fn ($q) => $q->where('franchise_id', $franchiseId));
        $month = (clone $sales)->whereBetween('sale_date', [now()->startOfMonth(), now()->endOfMonth()]);
        $pending = $actor->isSalesHead() ? 'sales_head' : ($actor->isAdmin() ? 'admin' : 'warehouse');
        $pendingRequests = OperationRequest::query();
        if ($actor->isFinance()) {
            $pendingRequests->where('user_id', '!=', $actor->id)->where(function ($query) {
                $query->where(fn ($q) => $q->where('type', 'expense')->where('status', 'submitted'))
                    ->orWhere(fn ($q) => $q->where('type', 'funds')->where('status', 'approved'));
            });
        } elseif ($actor->isAdmin()) {
            $pendingRequests->where('user_id', '!=', $actor->id)->where('status', 'submitted')->whereIn('type', ['funds', 'travel']);
        } else {
            $pendingRequests->where('user_id', $actor->id)->where('status', 'submitted');
        }

        $financial = $actor->isFranchisePartner() || $actor->isAdmin() || $actor->isFinance() || $actor->isSalesHead();
        $payments = PaymentSubmission::where('status', 'accepted')
            ->when($actor->isFranchisePartner(), fn ($q) => $q->where('franchise_id', $actor->franchise_id ?? 0));
        $topCustomers = $actor->isFranchisePartner() ? Sale::query()
            ->join('customers', 'customers.id', '=', 'sales.customer_id')
            ->where('sales.franchise_id', $actor->franchise_id ?? 0)
            ->groupBy('customers.id', 'customers.name')->selectRaw('customers.name, SUM(sales.final_amount) as total')
            ->orderByDesc('total')->orderBy('customers.id')->limit(10)->get() : [];
        $pendingInvoices = $actor->isFinance() || $actor->isAdmin()
            ? Order::whereNotNull('closed_at')->whereNull('efris_reference')->orderBy('closed_at')->get(['id', 'order_number'])
            : [];

        $field = ($actor->isAgronomist() || $actor->isSalesHead()) ? $this->fieldProgress($actor) : [];
        $totals = [];
        if ($actor->isAgronomist() || $actor->isSalesHead()) {
            foreach (['This week', 'This month', 'Last week'] as $period) {
                $rows = collect($field)->where('period', $period);
                $retail = $rows->where('activity', 'Retailer visit');
                $totals[] = ['period' => $period, 'planned' => $rows->count(), 'verified' => $rows->where('status', 'Visit verified')->count(), 'retail_planned' => $retail->count(), 'retail_verified' => $retail->where('status', 'Visit verified')->count()];
            }
        }

        return response()->json(['data' => [
            ...$meta,
            ...($actor->isWarehouse() ? $this->warehouseSummary() : []),
            'activity_totals' => $totals,
            'field_progress' => $field,
            'payments_month' => $financial ? (float) (clone $payments)->whereBetween('accepted_at', [now()->startOfMonth(), now()])->sum('verified_amount') : null,
            'payments_today' => $financial ? (float) (clone $payments)->whereDate('accepted_at', today())->sum('verified_amount') : null,
            'overdue_amount' => $financial ? $due->where('received_at', '<', now()->subDays(15))->sum(fn ($o) => max(0, ($o->received_amount ?? $o->total_amount) - $o->amount_paid)) : null,
            'pending_invoices' => $pendingInvoices, 'top_customers' => $topCustomers,
            'monthly_expenses' => $spent, 'monthly_budget' => $budget, 'budget_used_percentage' => $budget > 0 ? round($spent / $budget * 100, 1) : null,
            'monthly_sales' => $actor->isAgronomist() ? null : (float) (clone $month)->sum('final_amount'),
            'monthly_margin' => $actor->isFranchisePartner() ? round((float) (clone $month)->sum('final_amount') - (float) (clone $month)->sum('total_cost'), 2) : null,
            'ytd_sales' => $actor->isAgronomist() ? null : (float) (clone $sales)->whereYear('sale_date', now()->year)->sum('final_amount'),
            'weekly_sales' => $actor->isAgronomist() ? null : (float) (clone $sales)->whereBetween('sale_date', [now()->startOfWeek(), now()->endOfWeek()])->sum('final_amount'),
            'outstanding' => $actor->isFranchisePartner() ? $actor->franchise?->account_balance : ($actor->isAgronomist() ? null : Franchise::sum('account_balance')),
            'available_credit' => $creditPosition['available_credit'] ?? null,
            'credit_exposure' => $creditPosition['credit_exposure'] ?? null,
            'committed_credit' => $creditPosition['committed_credit'] ?? null,
            'oldest_outstanding_days' => $oldestOutstanding ? max(0, (int) Carbon::parse($oldestOutstanding)->diffInDays(now())) : null,
            'stock_value' => $actor->isFranchisePartner() ? FranchiseInventory::where('franchise_id', $franchiseId)->sum('total_value') : null,
            'overdue_orders' => $due->map(fn ($order) => ['id' => $order->id, 'number' => $order->order_number, 'amount' => $order->balance_due, 'days' => (int) $order->received_at->diffInDays(now()), 'due_at' => $order->received_at->copy()->addDays(15)->toDateString()]),
            'pending_order_reviews' => ($actor->isAdmin() || $actor->isSalesHead() || $actor->isWarehouse()) ? (clone $orders)->where('review_stage', $pending)->count() : 0,
            'pending_return_reviews' => ($actor->isAdmin() || $actor->isSalesHead()) ? GoodsReturn::where('status', $pending)->count() : null,
            'pending_requests' => $pendingRequests->count(),
            'approved_funds' => $actor->isFinance() ? (clone $pendingRequests)->where('type', 'funds')->count() : null,
            'pending_expenses' => $actor->isFinance() ? (clone $pendingRequests)->where('type', 'expense')->count() : null,
            'achievements' => TargetProgressService::summary($actor),
        ]]);
    }

    private function physicalStockSummary(): array
    {
        $weekStart = today()->startOfWeek(Carbon::SUNDAY);
        $outlets = Franchise::where('is_active', true)->select(['id', 'name'])
            ->withSum('inventories as stock_value', 'total_value')->orderBy('name')->get();
        $checks = DB::table('stock_checks as checks')
            ->where('checks.counted_at', '>=', $weekStart)
            ->whereNotExists(fn ($query) => $query->selectRaw('1')->from('stock_checks as newer')
                ->whereColumn('newer.franchise_id', 'checks.franchise_id')
                ->where(fn ($newer) => $newer->whereColumn('newer.counted_at', '>', 'checks.counted_at')
                    ->orWhere(fn ($tie) => $tie->whereColumn('newer.counted_at', 'checks.counted_at')
                        ->whereColumn('newer.id', '>', 'checks.id'))))
            ->whereIn('checks.franchise_id', $outlets->modelKeys())
            ->get(['checks.id', 'checks.franchise_id', 'checks.lines', 'checks.counted_at'])
            ->keyBy('franchise_id');

        return [
            'outlets_checked' => $checks->count(),
            'outlets_total' => $outlets->count(),
            'stock_check_outlets' => $outlets->map(function (Franchise $outlet) use ($checks) {
                $check = $checks->get($outlet->id);
                $variance = $check ? collect(json_decode($check->lines, true, flags: JSON_THROW_ON_ERROR))
                    ->filter(fn ($line) => ($line['difference'] ?? 0) != 0)->count() : null;

                return ['id' => $outlet->id, 'name' => $outlet->name, 'stock_value' => (float) $outlet->stock_value, 'check_id' => $check?->id, 'variances' => $variance, 'counted_at' => $check?->counted_at];
            })->values(),
        ];
    }

    private function officeSummary(User $actor): array
    {
        if (! $actor->franchise_id) {
            return [];
        }

        $sales = Sale::where('franchise_id', $actor->franchise_id)->where('created_by', $actor->id);
        $today = (clone $sales)->whereDate('sale_date', today());
        $stock = FranchiseInventory::where('franchise_id', $actor->franchise_id)
            ->whereHas('product', fn ($query) => $query->where('is_active', true));
        $recent = $sales->latest('id')->limit(4)->get(['id', 'sale_number', 'sale_date', 'final_amount', 'payment_method', 'payment_status']);
        $byTier = (clone $today)->selectRaw('price_tier, SUM(final_amount) as total')
            ->groupBy('price_tier')->pluck('total', 'price_tier');

        return [
            'office_sales_today' => (float) (clone $today)->sum('final_amount'),
            'office_sales_count_today' => $today->count(),
            'office_sales_by_tier' => [
                'retailer' => (float) $byTier->get('retailer', 0),
                'farmer' => (float) $byTier->get('farmer', 0),
                'other' => (float) $byTier->except(['retailer', 'farmer'])->sum(),
            ],
            'office_stock_skus' => (clone $stock)->where('quantity', '>', 0)->count(),
            'office_low_stock' => $stock->whereColumn('quantity', '<=', 'reorder_level')->count(),
            'office_recent_sales' => $recent,
        ];
    }

    private function warehouseSummary(): array
    {
        $movements = StockMovement::whereDate('created_at', today());

        return [
            'stock_in_today' => (float) (clone $movements)->where('type', 'warehouse_in')->sum('quantity'),
            'stock_out_today' => abs((float) $movements->where('type', 'warehouse_out')->sum('quantity')),
            'ready_to_dispatch' => Order::readyToDispatch()->count(),
            'incoming_returns' => GoodsReturn::where('status', 'warehouse')->count(),
            'expiring_batches' => WarehouseReceiptService::expiringBatches(),
        ];
    }

    private function fieldProgress(User $actor): array
    {
        $sunday = today()->startOfWeek(Carbon::SUNDAY);
        $periods = ['Last week' => [$sunday->copy()->subWeek(), $sunday->copy()->subDay()], 'This week' => [$sunday, $sunday->copy()->addDays(6)], 'This month' => [today()->startOfMonth(), today()->endOfMonth()]];
        $result = [];
        foreach ($periods as $label => [$from,$to]) {
            $plans = OperationRequest::where('user_id', $actor->id)->where('type', 'travel')->where('status', '!=', 'rejected')
                ->whereBetween('details->week_start', [$from->toDateString(), $to->toDateString()])->get();
            $visits = OperationRequest::where('user_id', $actor->id)->where('type', 'checkin')->whereBetween('entry_date', [$from->toDateString(), $to->toDateString()])->get();
            foreach ($plans as $plan) {
                $zone = $plan->details['zone_id'] ?? null;
                $category = $plan->details['category'] ?? null;
                $start = Carbon::parse($plan->details['week_start']);
                $matched = $zone ? $visits->first(fn ($v) => $v->entry_date->between($start, $start->copy()->addDays(6)) && ($v->details['zone_id'] ?? null) == $zone && ($v->details['category'] ?? null) === $category && ($v->details['inside_zone'] ?? false)) : null;
                $verified = $matched !== null;
                if ($verified) {
                    $visits = $visits->reject(fn ($v) => $v->id === $matched->id);
                }
                $result[] = ['period' => $label, 'title' => $plan->title, 'activity' => $category, 'status' => ! $zone ? 'No planned boundary recorded' : ($verified ? 'Visit verified' : 'No matching check-in')];
            }
        }

        return $result;
    }

    public function reviewOrder(Request $request, Order $order): JsonResponse
    {
        $data = $request->validate(['approve' => 'required|boolean', 'notes' => 'required|string|max:3000']);

        return response()->json(['data' => ReviewService::review($order, $request->user(), $data['approve'], $data['notes'])]);
    }

    public function targets(Request $request): JsonResponse
    {
        $actor = $request->user();
        abort_unless($actor->isAdmin() || $actor->isSalesHead() || $actor->isFranchisePartner(), 403);
        $query = SalesTarget::query();
        if ($actor->isFranchisePartner()) {
            $query->where('franchise_id', $actor->franchise_id);
        }
        if ($actor->isSalesHead()) {
            $query->where(fn ($q) => $q->whereNull('user_id')->orWhere('user_id', $actor->id));
        }
        $targets = $query->orderByDesc('year')->orderByDesc('month')->paginate(30);
        $progress = TargetProgressService::calculate($targets->getCollection());
        $targets->getCollection()->transform(fn ($target) => [...$target->toArray(), ...$progress[$target->id]]);

        return response()->json($targets);
    }

    public function storeTarget(Request $request): JsonResponse
    {
        abort_unless($request->user()->isAdmin(), 403);
        $data = $request->validate(['franchise_id' => 'required|integer|exists:franchises,id', 'user_id' => 'nullable|integer|exists:users,id', 'product_id' => 'nullable|integer|exists:products,id', 'product_category_id' => 'nullable|integer|exists:categories,id', 'target_amount' => 'required|numeric|gt:0', 'period' => ['required', Rule::in(['weekly', 'monthly', 'yearly'])], 'starts_on' => 'required|date', 'ends_on' => 'required|date|after_or_equal:starts_on']);
        $date = Carbon::parse($data['starts_on']);
        $data['month'] = $date->month;
        $data['year'] = $date->year;
        if (! empty($data['user_id'])) {
            abort_unless(User::findOrFail($data['user_id'])->isSalesHead(), 422, 'Choose a Sales Head for a user target.');
        }

        return response()->json(['data' => SalesTarget::create($data)], 201);
    }

    public function zones(Request $request): JsonResponse
    {
        return response()->json(['data' => FieldZone::where('active', true)->when(! $request->user()->isAdmin(), fn ($q) => $q->where(fn ($q) => $q->whereNull('user_id')->orWhere('user_id', $request->user()->id)))->get()]);
    }

    public function storeZone(Request $request): JsonResponse
    {
        abort_unless($request->user()->isAdmin(), 403);
        $data = $request->validate(['name' => 'required|string|max:255', 'latitude' => 'required|numeric|between:-90,90', 'longitude' => 'required|numeric|between:-180,180', 'radius_meters' => 'required|integer|between:20,50000', 'user_id' => 'nullable|integer|exists:users,id']);

        return response()->json(['data' => FieldZone::create($data)], 201);
    }

    public function options(Request $request): JsonResponse
    {
        $actor = $request->user();
        abort_unless($actor->isAdmin() || $actor->isSalesHead() || $actor->isFinance() || $actor->isWarehouse(), 403);

        return response()->json(['data' => ['franchises' => Franchise::where('is_active', true)->get(['id', 'name']), 'users' => $actor->isAdmin() ? User::with('role:id,name')->whereHas('role', fn ($q) => $q->whereIn('name', ['Sales Head', 'Field Agronomist']))->get(['id', 'name', 'role_id']) : [], 'products' => Product::where('is_active', true)->get(['id', 'name', 'sku']),
            'roles' => $actor->isAdmin() ? Role::all(['id', 'name']) : [],
            'categories' => Category::all(['id', 'name']),
            'districts' => $actor->isAdmin() ? District::orderBy('name')->get(['id', 'name', 'region_id']) : [],
            'regions' => $actor->isAdmin() ? Region::all(['id', 'name']) : [],
        ]]);
    }

    public function customers(Request $request): JsonResponse
    {
        abort_unless($request->user()->isAdmin(), 403);

        return response()->json(Customer::with(['franchise:id,name', 'district:id,name'])->latest()->paginate(30));
    }

    public function storeCustomer(Request $request): JsonResponse
    {
        abort_unless($request->user()->isAdmin(), 403);
        $data = $request->validate(['name' => 'required|string|max:255', 'phone' => 'required|string|max:30', 'customer_type' => 'required|in:farmer,retailer', 'franchise_id' => 'required|integer|exists:franchises,id', 'district_id' => 'required|integer|exists:districts,id', 'address' => 'nullable|string|max:1000']);
        $franchise = Franchise::findOrFail($data['franchise_id']);
        $district = District::findOrFail($data['district_id']);
        abort_if($franchise->region_id && $district->region_id !== $franchise->region_id, 422, 'Choose a district within this franchise’s assigned region.');

        return response()->json(['data' => Customer::create([...$data, 'created_by' => $request->user()->id, 'is_active' => true, 'customer_code' => 'CUS-'.Str::upper((string) Str::ulid())])], 201);
    }
}

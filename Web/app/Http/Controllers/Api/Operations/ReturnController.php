<?php

namespace App\Http\Controllers\Api\Operations;

use App\Events\BusinessDataChanged;
use App\Http\Controllers\Controller;
use App\Models\GoodsReturn;
use App\Models\Order;
use App\Models\User;
use App\Services\ActivityLogger;
use App\Services\CreditNoteService;
use App\Services\NotificationService;
use App\Services\OrderService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Illuminate\Validation\ValidationException;

class ReturnController extends Controller
{
    public function index(Request $request): JsonResponse
    {
        $query = GoodsReturn::with(['order:id,order_number', 'franchise:id,name', 'user:id,name']);
        if ($request->user()->isFranchisePartner()) {
            $query->where('franchise_id', $request->user()->franchise_id);
        } else {
            abort_unless($request->user()->isAdmin() || $request->user()->isSalesHead() || $request->user()->isWarehouse(), 403);
        }

        $filters = $request->validate(['status' => 'sometimes|in:sales_head,admin,warehouse,in_transit,received,declined']);

        return response()->json($query->when($filters['status'] ?? null, fn ($query, $status) => $query->where('status', $status))->latest()->paginate(20));
    }

    public function eligible(Request $request): JsonResponse
    {
        abort_unless($request->user()->isFranchisePartner(), 403);

        return response()->json(['data' => Order::where('franchise_id', $request->user()->franchise_id)->where('delivery_status', 'confirmed')->with(['items.product', 'stockReceipt.items'])->latest()->paginate(50)]);
    }

    public function store(Request $request): JsonResponse
    {
        abort_unless($request->user()->isFranchisePartner() && $request->user()->franchise?->is_active, 403);
        $data = $request->validate(['order_id' => 'required|integer|exists:orders,id', 'reason' => 'required|string|max:3000', 'transport' => 'required|string|max:255', 'items' => 'required|array|min:1|max:100', 'items.*.product_id' => 'required|integer|distinct|exists:products,id', 'items.*.quantity' => 'required|numeric|gt:0', 'photos' => 'required|array|min:1|max:5', 'photos.*' => 'required|image|max:5120']);
        $return = DB::transaction(function () use ($request, $data) {
            $order = Order::whereKey($data['order_id'])->lockForUpdate()->firstOrFail();
            abort_unless($order->franchise_id === $request->user()->franchise_id, 403);
            if ($order->delivery_status !== 'confirmed') {
                throw ValidationException::withMessages(['order_id' => 'Choose an order whose delivery has been accepted.']);
            }
            $previous = GoodsReturn::where('order_id', $order->id)->whereNotIn('status', ['declined'])->get();
            $lines = [];
            foreach ($data['items'] as $input) {
                $ordered = $order->items()->where('product_id', $input['product_id'])->first();
                $received = $order->stockReceipt?->items()->where('product_id', $input['product_id'])->sum('received_quantity') ?? 0;
                $already = $previous->sum(fn ($record) => collect($record->items)->where('product_id', $input['product_id'])->sum('quantity'));
                if (! $ordered || (float) $input['quantity'] + $already > $received) {
                    throw ValidationException::withMessages(['items' => 'The return quantity exceeds the unreturned quantity received on this order.']);
                }
                $lines[] = ['product_id' => $ordered->product_id, 'product_name' => $ordered->product->name, 'quantity' => (float) $input['quantity'], 'unit_price' => $ordered->unit_price, 'batch_number' => $ordered->dispatch_lot['batch'] ?? null, 'expires_at' => $ordered->dispatch_lot['expiry'] ?? null];
            }
            $photos = array_map(fn ($photo) => $photo->store('return-photos', 'local'), $request->file('photos', []));

            return GoodsReturn::create(['number' => 'RET-'.Str::upper((string) Str::ulid()), 'order_id' => $order->id, 'franchise_id' => $order->franchise_id, 'user_id' => $request->user()->id, 'reason' => $data['reason'], 'transport' => $data['transport'], 'items' => $lines, 'photos' => $photos, 'status' => 'sales_head']);
        });
        $this->notify($return);

        return response()->json(['data' => $return], 201);
    }

    public function review(Request $request, GoodsReturn $return): JsonResponse
    {
        $data = $request->validate(['approve' => 'required|boolean', 'notes' => 'required|string|max:3000']);
        $return = DB::transaction(function () use ($request, $return, $data) {
            $record = GoodsReturn::whereKey($return->id)->lockForUpdate()->firstOrFail();
            $actor = $request->user();
            $approve = (bool) $data['approve'];
            $canReview = match ($record->status) {
                'sales_head' => $actor->isSalesHead(),
                'admin' => $actor->isAdmin(),
                'warehouse' => $actor->isWarehouse() && ! $approve,
                'in_transit' => $actor->isWarehouse() && $approve,
                default => false,
            };
            abort_unless($canReview, 403, 'This action is unavailable at the current return stage.');
            $history = $record->history ?? [];
            $history[] = ['stage' => $record->status, 'user_id' => $actor->id, 'name' => $actor->name, 'approved' => $approve, 'notes' => $data['notes'], 'at' => now()->toIso8601String()];
            $next = $approve ? match ($record->status) {
                'sales_head' => 'admin',
                'admin' => 'warehouse',
                'in_transit' => 'received',
            } : 'declined';
            if ($next === 'received') {
                $note = CreditNoteService::receiveSalesReturn($record, $actor);
                $record->credit_note_id = $note->id;
                BusinessDataChanged::publish('stock', $record->franchise_id);
                BusinessDataChanged::publish('payments', $record->franchise_id);
            }
            $record->fill(['status' => $next, 'history' => $history])->save();
            ActivityLogger::log('return.reviewed', $record->number.' '.$next, $record, $actor->id, end($history));

            return $record;
        });
        $this->notify($return);

        return response()->json(['data' => $return]);
    }

    public function dispatch(Request $request, GoodsReturn $return): JsonResponse
    {
        $actor = $request->user();
        abort_unless($actor->isFranchisePartner() && $actor->franchise?->is_active && $actor->franchise_id === $return->franchise_id, 403);

        $return = DB::transaction(function () use ($return, $actor) {
            $record = GoodsReturn::whereKey($return->id)->lockForUpdate()->firstOrFail();
            if ($record->status !== 'warehouse') {
                throw ValidationException::withMessages(['return' => 'A return can only be dispatched after Sales Head and Admin approval.']);
            }
            if (! $record->items) {
                throw ValidationException::withMessages(['items' => 'Add at least one returned product.']);
            }

            CreditNoteService::dispatchSalesReturn($record, $actor);
            $history = $record->history ?? [];
            $history[] = ['stage' => 'dispatch', 'user_id' => $actor->id, 'name' => $actor->name, 'at' => now()->toIso8601String()];
            $record->update(['status' => 'in_transit', 'history' => $history]);
            ActivityLogger::log('return.dispatched', $record->number.' in transit', $record, $actor->id, end($history));
            BusinessDataChanged::publish('stock', $record->franchise_id);

            return $record;
        });
        $this->notify($return);

        return response()->json(['data' => $return]);
    }

    public function photo(Request $request, GoodsReturn $return, int $index): mixed
    {
        $actor = $request->user();
        abort_unless($actor->isAdmin() || $actor->isSalesHead() || $actor->isWarehouse() || ($actor->isFranchisePartner() && $actor->franchise_id === $return->franchise_id), 403);
        abort_unless(isset($return->photos[$index]), 404);

        return response()->file(storage_path('app/private/'.$return->photos[$index]), ['Cache-Control' => 'private, no-store']);
    }

    private function notify(GoodsReturn $return): void
    {
        $ids = User::orderWatchers()->whereHas('role', fn ($query) => $query->whereIn('name', ['Sales Head', 'System Administrator', 'Warehouse']))
            ->pluck('id')->merge(OrderService::franchiseUserIds($return->franchise_id))->unique()->all();
        $message = match ($return->status) {
            'sales_head' => 'Submitted for Sales Head review.',
            'admin' => 'Approved by Sales Head and awaiting Admin review.',
            'warehouse' => 'Approved. The franchise can now dispatch the goods.',
            'in_transit' => 'Dispatched and in transit to Central Warehouse.',
            'received' => 'Received and confirmed by Central Warehouse. Stock and account credit have been posted.',
            'declined' => 'Declined. Open the return for the review notes.',
        };
        NotificationService::send($ids, 'Goods return '.$return->number, $message, 'order', GoodsReturn::class, $return->id, 'operations/returns');
        BusinessDataChanged::publish('orders', $return->franchise_id);
    }
}

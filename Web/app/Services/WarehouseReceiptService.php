<?php

namespace App\Services;

use App\Events\BusinessDataChanged;
use App\Models\Order;
use App\Models\StockMovement;
use App\Models\User;
use App\Models\WarehouseInventory;
use App\Models\WarehouseReceipt;
use App\Models\WarehouseReceiptItem;
use Illuminate\Support\Collection;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

class WarehouseReceiptService
{
    /**
     * @param  array{source: string, supplier: string, reference: string, received_at: string, notes?: ?string, idempotency_key: string, items: list<array{product_id: int|string, batch_number: string, manufactured_at?: ?string, expires_at?: ?string, received_quantity: float|string, accepted_quantity: float|string, unit_cost?: float|string|null, notes?: ?string}>}  $data
     */
    public function post(User $actor, array $data): WarehouseReceipt
    {
        abort_unless($actor->canManageOrders(), 403);

        $items = array_map(fn (array $item) => [
            'product_id' => (int) $item['product_id'],
            'batch_number' => $item['batch_number'],
            'manufactured_at' => $item['manufactured_at'] ?? null,
            'expires_at' => $item['expires_at'] ?? null,
            'received_quantity' => (float) $item['received_quantity'],
            'accepted_quantity' => (float) $item['accepted_quantity'],
            'unit_cost' => isset($item['unit_cost']) ? (float) $item['unit_cost'] : null,
            'notes' => $item['notes'] ?? null,
        ], $data['items']);
        $header = [
            'source' => $data['source'],
            'supplier' => $data['supplier'],
            'reference' => $data['reference'],
            'received_at' => $data['received_at'],
            'received_by' => $actor->id,
            'notes' => $data['notes'] ?? null,
        ];
        $requestHash = hash('sha256', json_encode([$header, $items], JSON_THROW_ON_ERROR));

        return DB::transaction(function () use ($actor, $data, $items, $header, $requestHash): WarehouseReceipt {
            $receipt = WarehouseReceipt::createOrFirst(
                ['idempotency_key' => $data['idempotency_key']],
                $header + ['request_hash' => $requestHash],
            );

            if (! $receipt->wasRecentlyCreated) {
                if (! hash_equals($receipt->request_hash, $requestHash)) {
                    throw ValidationException::withMessages(['idempotency_key' => 'This receipt was already posted. Open it from receipt history or start a new receipt.']);
                }

                return $receipt->loadDetails();
            }

            $receipt->update(['receipt_number' => sprintf('WH-%s-%06d', now()->format('Ym'), $receipt->id)]);
            $productIds = collect($items)
                ->filter(fn (array $item) => $item['accepted_quantity'] > 0)
                ->pluck('product_id')->unique()->sort()->values();
            $recordedAt = now();
            foreach ($productIds as $productId) {
                WarehouseInventory::query()->insertOrIgnore([
                    'product_id' => $productId,
                    'quantity' => 0,
                    'reserved_quantity' => 0,
                    'reorder_level' => 0,
                    'created_at' => $recordedAt,
                    'updated_at' => $recordedAt,
                ]);
            }

            $inventory = WarehouseInventory::whereIn('product_id', $productIds)->orderBy('product_id')->lockForUpdate()->get()->keyBy('product_id');

            foreach ($items as $item) {
                $accepted = $item['accepted_quantity'];
                $line = $receipt->items()->create($item + ['remaining_quantity' => $accepted]);
                if ($accepted <= 0) {
                    continue;
                }
                $stock = $inventory->get($item['product_id']);
                $stock->quantity = (float) $stock->quantity + $accepted;
                $stock->last_restocked_at = $recordedAt;
                $stock->save();
                StockMovement::log('warehouse_in', $item['product_id'], $accepted, $item['unit_cost'] ?? 0, WarehouseReceiptItem::class, $line->id, "Receipt {$receipt->receipt_number}, batch {$line->batch_number}", $actor->id);
            }

            if ($productIds->isNotEmpty()) {
                BusinessDataChanged::publish('stock');
            }

            NotificationService::sendToAdministrators(
                $actor,
                'Stock receipt — '.$receipt->receipt_number,
                $actor->name.' recorded an inbound warehouse receipt.',
                'inventory',
                WarehouseReceipt::class,
                $receipt->id,
            );

            return $receipt->loadDetails();
        }, 3);
    }

    /**
     * Called inside the transaction holding the matching warehouse inventory row lock.
     *
     * @return list<array{batch: ?string, expiry: ?string, quantity: float, receipt_item_id: ?int}>
     */
    public static function deductLots(int $productId, float $quantity): array
    {
        $lots = WarehouseReceiptItem::where('product_id', $productId)->where('remaining_quantity', '>', 0)
            ->orderByRaw('CASE WHEN expires_at IS NULL THEN 1 ELSE 0 END')
            ->orderBy('expires_at')->orderBy('id')->lockForUpdate()->get();
        $allocations = [];
        $remaining = $quantity;
        foreach ($lots as $lot) {
            $allocated = min((float) $lot->remaining_quantity, $remaining);
            $lot->update(['remaining_quantity' => (float) $lot->remaining_quantity - $allocated]);
            $allocations[] = [
                'batch' => $lot->batch_number,
                'expiry' => $lot->expires_at?->toDateString(),
                'quantity' => $allocated,
                'receipt_item_id' => $lot->id,
            ];
            $remaining = round($remaining - $allocated, 2);
            if ($remaining <= 0) {
                break;
            }
        }

        if ($allocations && $remaining > 0) {
            $allocations[] = ['batch' => null, 'expiry' => null, 'quantity' => $remaining, 'receipt_item_id' => null];
        }

        return $allocations;
    }

    public static function expiringBatches(): Collection
    {
        $cutoff = today()->addDays(90)->toDateString();
        $lots = DB::table('warehouse_receipt_items')->where('remaining_quantity', '>', 0);
        $tracked = (clone $lots)->join('products', 'products.id', '=', 'warehouse_receipt_items.product_id')
            ->where('products.is_active', true)->where('warehouse_receipt_items.expires_at', '<=', $cutoff)
            ->orderBy('warehouse_receipt_items.expires_at')->limit(3)
            ->get(['products.sku', 'warehouse_receipt_items.batch_number as batch', 'warehouse_receipt_items.expires_at', 'remaining_quantity as available_quantity']);

        $trackedByProduct = $lots->selectRaw('product_id, SUM(remaining_quantity) AS remaining')->groupBy('product_id');
        $untracked = WarehouseInventory::AVAILABLE_QUANTITY_SQL.' - COALESCE(tracked_lots.remaining, 0)';
        $legacy = DB::table('warehouse_inventories')->join('products', 'products.id', '=', 'warehouse_inventories.product_id')
            ->leftJoinSub($trackedByProduct, 'tracked_lots', 'tracked_lots.product_id', '=', 'products.id')
            ->where('products.is_active', true)->where('products.expires_at', '<=', $cutoff)
            ->whereRaw($untracked.' > 0')->orderBy('products.expires_at')->limit(3)
            ->select(['products.sku', 'products.batch_number as batch', 'products.expires_at'])
            ->selectRaw($untracked.' AS available_quantity')->get();

        return $tracked->concat($legacy)->sortBy('expires_at')->take(3)->values();
    }

    public static function releaseReservation(Order $order): void
    {
        foreach ($order->items->sortBy('product_id') as $item) {
            $quantity = (float) $item->quantity;
            if ($quantity <= 0) {
                continue;
            }

            $stock = WarehouseInventory::where('product_id', $item->product_id)->lockForUpdate()->firstOrFail();
            $stock->reserved_quantity = max(0, (float) $stock->reserved_quantity - $quantity);
            $stock->save();

            foreach ($item->dispatch_lot['lots'] ?? [] as $allocation) {
                $lotId = $allocation['receipt_item_id'] ?? null;
                if ($lotId === null) {
                    continue;
                }
                $line = WarehouseReceiptItem::where('product_id', $item->product_id)->lockForUpdate()->findOrFail($lotId);
                $line->update(['remaining_quantity' => min((float) $line->accepted_quantity, (float) $line->remaining_quantity + (float) $allocation['quantity'])]);
            }
        }
    }

    public function reverse(User $actor, WarehouseReceipt $receipt, string $reason): WarehouseReceipt
    {
        abort_unless($actor->isAdmin(), 403);

        return DB::transaction(function () use ($actor, $receipt, $reason): WarehouseReceipt {
            $receipt = WarehouseReceipt::query()->lockForUpdate()->findOrFail($receipt->id);
            if ($receipt->reversed_at) {
                return $receipt->loadDetails();
            }

            $productIds = $receipt->items()->where('accepted_quantity', '>', 0)->pluck('product_id')->unique();
            $inventory = WarehouseInventory::whereIn('product_id', $productIds)->orderBy('product_id')->lockForUpdate()->get()->keyBy('product_id');
            $items = $receipt->items()->lockForUpdate()->get();
            foreach ($items->groupBy('product_id') as $productId => $productItems) {
                $accepted = (float) $productItems->sum('accepted_quantity');
                $stock = $inventory->get($productId);
                if ($accepted > 0 && ($productItems->contains(fn (WarehouseReceiptItem $item) => $item->accepted_quantity !== $item->remaining_quantity)
                    || ! $stock || round($stock->available_quantity, 2) < round($accepted, 2))) {
                    throw ValidationException::withMessages(['reason' => 'Stock from this receipt has already been reserved, dispatched or adjusted.']);
                }
            }

            foreach ($items as $item) {
                $accepted = (float) $item->accepted_quantity;
                if ($accepted <= 0) {
                    continue;
                }
                $stock = $inventory->get($item->product_id);
                $stock->quantity = (float) $stock->quantity - $accepted;
                $stock->save();
                $item->update(['remaining_quantity' => 0]);
                StockMovement::log('adjustment', $item->product_id, -$accepted, (float) $item->unit_cost, WarehouseReceiptItem::class, $item->id, "Receipt {$receipt->receipt_number} reversed. {$reason}", $actor->id);
            }
            $receipt->update(['reversed_at' => now(), 'reversed_by' => $actor->id, 'reversal_reason' => $reason]);

            if ($productIds->isNotEmpty()) {
                BusinessDataChanged::publish('stock');
            }

            $recipients = User::activeAdministrators()->pluck('id')
                ->push($receipt->received_by)->reject(fn ($id) => (int) $id === $actor->id);
            NotificationService::send(
                $recipients->all(),
                'Stock receipt reversed — '.$receipt->receipt_number,
                $actor->name.' reversed the warehouse receipt.',
                'inventory',
                WarehouseReceipt::class,
                $receipt->id,
            );

            return $receipt->loadDetails();
        }, 3);
    }

    public function adjust(User $actor, int $productId, float $quantity, ?float $reorderLevel, ?string $reason): WarehouseInventory
    {
        abort_unless($actor->canManageOrders(), 403);

        return DB::transaction(function () use ($actor, $productId, $quantity, $reorderLevel, $reason): WarehouseInventory {
            $stock = WarehouseInventory::where('product_id', $productId)->lockForUpdate()->first();
            $previous = (float) ($stock?->quantity ?? 0);
            if ($quantity > $previous) {
                throw ValidationException::withMessages(['quantity' => 'Use Stock In to increase warehouse stock for an import or local purchase.']);
            }
            if ($quantity < (float) ($stock?->reserved_quantity ?? 0)) {
                throw ValidationException::withMessages(['quantity' => 'Warehouse stock cannot be set below the quantity reserved for orders.']);
            }

            $difference = round($previous - $quantity, 2);
            if ($difference > 0 && blank($reason)) {
                throw ValidationException::withMessages(['reason' => 'Enter a reason for decreasing stock.']);
            }

            $stock ??= WarehouseInventory::firstOrCreate(['product_id' => $productId]);
            $stock->quantity = $quantity;
            $stock->reorder_level = $reorderLevel ?? $stock->reorder_level;
            $changed = $stock->isDirty();
            $stock->save();
            if ($difference > 0) {
                self::deductLots($productId, $difference);
                StockMovement::log('adjustment', $productId, -$difference, 0, WarehouseInventory::class, $stock->id, $reason, $actor->id);
                NotificationService::sendToAdministrators(
                    $actor,
                    'Warehouse stock adjusted',
                    $actor->name.' reduced recorded stock for a warehouse item.',
                    'inventory',
                    WarehouseInventory::class,
                    $stock->id,
                );
            }
            if ($changed) {
                BusinessDataChanged::publish('stock');
            }

            return $stock->load('product');
        }, 3);
    }
}

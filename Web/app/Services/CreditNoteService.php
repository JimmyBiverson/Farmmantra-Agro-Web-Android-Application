<?php

namespace App\Services;

use App\Models\CreditNote;
use App\Models\Franchise;
use App\Models\FranchiseInventory;
use App\Models\GoodsReturn;
use App\Models\Product;
use App\Models\StockMovement;
use App\Models\User;
use App\Models\WarehouseInventory;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

/**
 * Credit notes (price/amount corrections) and sales returns (goods sent back
 * to the warehouse). Both reduce the franchise balance and appear in the
 * "Debit" column of the account statement.
 */
class CreditNoteService
{
    public static function issueCreditNote(Franchise $franchise, User $actor, float $amount, string $reason, ?int $orderId = null): CreditNote
    {
        if ($amount <= 0) {
            throw ValidationException::withMessages(['amount' => 'Amount must be greater than zero.']);
        }

        return DB::transaction(function () use ($franchise, $actor, $amount, $reason, $orderId) {
            $note = CreditNote::create([
                'note_number' => CreditNote::generateNumber('credit_note'),
                'franchise_id' => $franchise->id,
                'type' => 'credit_note',
                'order_id' => $orderId,
                'amount' => round($amount, 2),
                'reason' => $reason,
                'created_by' => $actor->id,
            ]);
            $note->update(['signature_number' => SignatureService::sign($actor, 'credit_note_issued', $note, ['amount' => (string) $note->amount])->signature_number]);

            LedgerService::settle($franchise, 'credit_note', (float) $note->amount, "Credit note {$note->note_number}: {$reason}", $note, $note->note_number, $actor->id);
            PaymentService::allocateOutstanding($franchise->fresh());
            ActivityLogger::log('credit_note.issued', "Credit note {$note->note_number} for {$franchise->name}", $note, $actor->id, ['amount' => $note->amount]);
            self::notify($franchise, "Credit note {$note->note_number} of ".number_format((float) $note->amount).' UGX was issued to your account.');

            return $note;
        });
    }

    /** The caller holds the return lock and records dispatch in the same transaction. */
    public static function dispatchSalesReturn(GoodsReturn $return, User $actor): void
    {
        $franchise = Franchise::whereKey($return->franchise_id)->lockForUpdate()->firstOrFail();
        foreach (collect($return->items)->sortBy('product_id') as $item) {
            $quantity = (float) $item['quantity'];
            $product = Product::findOrFail($item['product_id']);
            $inventory = FranchiseInventory::where('franchise_id', $franchise->id)
                ->where('product_id', $product->id)->lockForUpdate()->first();
            if ($quantity <= 0 || ! $inventory || (float) $inventory->quantity < $quantity) {
                throw ValidationException::withMessages(['items' => "{$franchise->name} does not hold {$quantity} of {$product->name} to return."]);
            }

            $inventory->quantity -= $quantity;
            $inventory->total_value = $inventory->quantity * (float) $product->standard_price;
            $inventory->save();

            StockMovement::log('franchise_out', $product->id, -$quantity, (float) ($item['unit_price'] ?? $product->standard_price), GoodsReturn::class, $return->id, "Goods return {$return->number} dispatched from {$franchise->name}", $actor->id);
        }
    }

    /** The caller holds the return lock and records receipt in the same transaction. */
    public static function receiveSalesReturn(GoodsReturn $return, User $actor): CreditNote
    {
        $franchise = Franchise::whereKey($return->franchise_id)->lockForUpdate()->firstOrFail();
        $lines = [];
        $amount = 0.0;
        foreach (collect($return->items)->sortBy('product_id') as $item) {
            $quantity = (float) $item['quantity'];
            $product = Product::findOrFail($item['product_id']);
            $unit = (float) ($item['unit_price'] ?? $product->standard_price);
            $subtotal = round($quantity * $unit, 2);
            $lines[] = ['product_id' => $product->id, 'product_name' => $product->name, 'quantity' => $quantity, 'unit_price' => $unit, 'subtotal' => $subtotal];
            $amount += $subtotal;

            $warehouse = WarehouseInventory::firstOrCreate(['product_id' => $product->id], ['quantity' => 0, 'reorder_level' => 0]);
            $warehouse = WarehouseInventory::whereKey($warehouse->id)->lockForUpdate()->firstOrFail();
            $warehouse->quantity += $quantity;
            $warehouse->save();
        }

        $note = CreditNote::create([
            'note_number' => CreditNote::generateNumber('sales_return'),
            'franchise_id' => $franchise->id,
            'type' => 'sales_return',
            'order_id' => $return->order_id,
            'amount' => round($amount, 2),
            'items' => $lines,
            'reason' => $return->reason,
            'created_by' => $actor->id,
        ]);
        $note->update(['signature_number' => SignatureService::sign($actor, 'sales_return_recorded', $note, ['items' => $lines])->signature_number]);

        foreach ($lines as $line) {
            StockMovement::log('warehouse_in', $line['product_id'], $line['quantity'], $line['unit_price'], CreditNote::class, $note->id, "Goods return {$return->number} received at Central Warehouse", $actor->id);
        }

        LedgerService::settle($franchise, 'sales_return', (float) $note->amount, "Sales return {$note->note_number}: {$return->reason}", $note, $note->note_number, $actor->id);
        PaymentService::allocateOutstanding($franchise->fresh());
        ActivityLogger::log('sales_return.recorded', "Sales return {$note->note_number} for {$franchise->name}", $note, $actor->id, ['amount' => $note->amount]);
        self::notify($franchise, "Sales return {$note->note_number} of ".number_format((float) $note->amount).' UGX was credited to your account.');

        return $note;
    }

    private static function notify(Franchise $franchise, string $message): void
    {
        NotificationService::send(
            OrderService::franchiseUserIds($franchise->id),
            'Account Credited',
            $message,
            'payment',
            Franchise::class,
            $franchise->id,
            'franchise/statement',
        );
    }
}

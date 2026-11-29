<?php

namespace App\Models;

use Database\Factories\WarehouseReceiptFactory;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;

class WarehouseReceipt extends Model
{
    /** @use HasFactory<WarehouseReceiptFactory> */
    use HasFactory;

    public const SOURCES = ['import' => 'Import', 'local_purchase' => 'Local Purchase'];

    protected $fillable = [
        'receipt_number', 'source', 'supplier', 'reference', 'received_at', 'received_by',
        'notes', 'idempotency_key', 'request_hash', 'reversed_at', 'reversed_by', 'reversal_reason',
    ];

    protected $hidden = ['idempotency_key', 'request_hash'];

    protected function casts(): array
    {
        return [
            'received_at' => 'date:Y-m-d',
            'reversed_at' => 'datetime',
            'total_received_quantity' => 'decimal:2',
            'total_accepted_quantity' => 'decimal:2',
        ];
    }

    public function items(): HasMany
    {
        return $this->hasMany(WarehouseReceiptItem::class)->orderBy('id');
    }

    public function receiver(): BelongsTo
    {
        return $this->belongsTo(User::class, 'received_by');
    }

    public function reversedBy(): BelongsTo
    {
        return $this->belongsTo(User::class, 'reversed_by');
    }

    public function scopeHistory(Builder $query, ?string $source): Builder
    {
        return $query->with('receiver:id,name')
            ->withCount('items')
            ->withSum('items as total_received_quantity', 'received_quantity')
            ->withSum('items as total_accepted_quantity', 'accepted_quantity')
            ->when($source, fn (Builder $query) => $query->where('source', $source))
            ->latest('id');
    }

    public function loadDetails(): self
    {
        $this->load(['items.product:id,name,sku,unit_of_measure', 'receiver:id,name', 'reversedBy:id,name']);
        $this->items->each(fn (WarehouseReceiptItem $item) => $item->product?->setAppends([]));
        $this->setAttribute('items_count', $this->items->count());
        $this->setAttribute('total_received_quantity', $this->items->sum('received_quantity'));
        $this->setAttribute('total_accepted_quantity', $this->items->sum('accepted_quantity'));

        return $this;
    }
}

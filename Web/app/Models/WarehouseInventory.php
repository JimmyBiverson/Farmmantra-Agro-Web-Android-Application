<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\HasMany;

class WarehouseInventory extends Model
{
    use HasFactory;

    public const AVAILABLE_QUANTITY_SQL = '(COALESCE(warehouse_inventories.quantity, 0) - COALESCE(warehouse_inventories.reserved_quantity, 0))';

    protected $fillable = [
        'product_id', 'quantity', 'reserved_quantity',
        'reorder_level', 'last_restocked_at',
    ];

    protected $casts = [
        'quantity' => 'decimal:2',
        'reserved_quantity' => 'decimal:2',
        'reorder_level' => 'decimal:2',
        'last_restocked_at' => 'datetime',
    ];

    protected $appends = ['physical_on_hand', 'available_quantity'];

    public function product()
    {
        return $this->belongsTo(Product::class);
    }

    public function availableLots(): HasMany
    {
        return $this->hasMany(WarehouseReceiptItem::class, 'product_id', 'product_id')
            ->where('remaining_quantity', '>', 0)->orderBy('id');
    }

    public function getAvailableQuantityAttribute(): float
    {
        return round((float) $this->quantity - (float) $this->reserved_quantity, 2);
    }

    public function getPhysicalOnHandAttribute(): float
    {
        return (float) $this->quantity;
    }

    public function getIsLowStockAttribute(): bool
    {
        return $this->available_quantity <= (float) $this->reorder_level;
    }

    public function scopeLowStock(Builder $query): Builder
    {
        return $query->whereRaw(self::AVAILABLE_QUANTITY_SQL.' <= COALESCE(warehouse_inventories.reorder_level, 0)');
    }

    public function scopeOutOfStock(Builder $query): Builder
    {
        return $query->whereRaw(self::AVAILABLE_QUANTITY_SQL.' <= 0');
    }
}

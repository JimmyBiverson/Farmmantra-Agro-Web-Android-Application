<?php

namespace App\Models;

use Database\Factories\WarehouseReceiptItemFactory;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class WarehouseReceiptItem extends Model
{
    /** @use HasFactory<WarehouseReceiptItemFactory> */
    use HasFactory;

    protected $fillable = [
        'product_id', 'batch_number', 'manufactured_at', 'expires_at', 'received_quantity',
        'accepted_quantity', 'remaining_quantity', 'unit_cost', 'notes',
    ];

    protected function casts(): array
    {
        return [
            'received_quantity' => 'decimal:2',
            'accepted_quantity' => 'decimal:2',
            'remaining_quantity' => 'decimal:2',
            'unit_cost' => 'decimal:2',
            'manufactured_at' => 'date:Y-m-d',
            'expires_at' => 'date:Y-m-d',
        ];
    }

    public function receipt(): BelongsTo
    {
        return $this->belongsTo(WarehouseReceipt::class, 'warehouse_receipt_id');
    }

    public function product(): BelongsTo
    {
        return $this->belongsTo(Product::class);
    }
}

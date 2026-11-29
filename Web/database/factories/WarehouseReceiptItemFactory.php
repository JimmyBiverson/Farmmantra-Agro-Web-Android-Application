<?php

namespace Database\Factories;

use App\Models\WarehouseReceipt;
use App\Models\WarehouseReceiptItem;
use Illuminate\Database\Eloquent\Factories\Factory;

/**
 * @extends Factory<WarehouseReceiptItem>
 */
class WarehouseReceiptItemFactory extends Factory
{
    /**
     * Define the model's default state.
     *
     * @return array<string, mixed>
     */
    public function definition(): array
    {
        return [
            'warehouse_receipt_id' => WarehouseReceipt::factory(),
            'batch_number' => fake()->bothify('LOT-####'),
            'received_quantity' => 10,
            'accepted_quantity' => 10,
            'remaining_quantity' => 10,
        ];
    }
}

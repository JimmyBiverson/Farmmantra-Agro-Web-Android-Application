<?php

namespace Database\Factories;

use App\Models\User;
use App\Models\WarehouseReceipt;
use Illuminate\Database\Eloquent\Factories\Factory;
use Illuminate\Support\Str;

/**
 * @extends Factory<WarehouseReceipt>
 */
class WarehouseReceiptFactory extends Factory
{
    /**
     * Define the model's default state.
     *
     * @return array<string, mixed>
     */
    public function definition(): array
    {
        return [
            'receipt_number' => 'WH-'.Str::ulid(),
            'source' => 'import',
            'supplier' => fake()->company(),
            'reference' => fake()->unique()->bothify('SHIP-#####'),
            'received_at' => today()->toDateString(),
            'received_by' => User::factory(),
            'idempotency_key' => (string) Str::uuid(),
            'request_hash' => hash('sha256', Str::random()),
        ];
    }
}

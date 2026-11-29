<?php

namespace Tests\Feature;

use App\Models\Category;
use App\Models\Franchise;
use App\Models\FranchiseInventory;
use App\Models\Order;
use App\Models\Product;
use App\Models\Role;
use App\Models\User;
use App\Models\WarehouseInventory;
use App\Models\WarehouseReceipt;
use App\Services\BusinessResetService;
use App\Services\WarehouseReceiptService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class WarehouseReceiptTest extends TestCase
{
    use RefreshDatabase;

    private const API = '/api/v1/staff/warehouse-receipts';

    private Product $product;

    private User $warehouse;

    protected function setUp(): void
    {
        parent::setUp();
        $this->warehouse = $this->userWithRole('Warehouse');
        $category = Category::create(['name' => 'Warehouse category', 'slug' => 'warehouse-category']);
        $this->product = Product::create([
            'name' => 'Warehouse product', 'sku' => 'STOCK-A', 'category_id' => $category->id,
            'unit_of_measure' => 'litres', 'standard_price' => 1500,
            'selling_price' => 2000, 'is_active' => true,
        ]);
    }

    public function test_import_posts_accepted_quantity_once_and_keeps_reservations_and_reorder_levels(): void
    {
        Sanctum::actingAs($this->warehouse);
        $stock = WarehouseInventory::create(['product_id' => $this->product->id, 'quantity' => 12, 'reserved_quantity' => 3, 'reorder_level' => 5]);
        $payload = $this->payload();
        $payload['items'][0]['accepted_quantity'] = 4.25;
        $payload['items'][0]['notes'] = '0.75 litres damaged';

        $new = $this->postJson(self::API, $payload)->assertCreated()
            ->assertJsonPath('data.source', 'import')
            ->assertJsonPath('data.receiver.id', $this->warehouse->id)
            ->assertJsonPath('data.total_received_quantity', '5.00')
            ->assertJsonPath('data.total_accepted_quantity', '4.25')
            ->assertJsonPath('data.items.0.batch_number', 'LOT-A')
            ->assertJsonPath('data.items.0.product.sku', $this->product->sku)
            ->assertJsonMissingPath('data.idempotency_key');
        $id = $new->json('data.id');
        $this->postJson(self::API, $payload)->assertOk()->assertJsonPath('data.id', $id);
        $this->postJson(self::API, array_replace($payload, ['supplier' => 'Changed supplier']))
            ->assertUnprocessable()->assertJsonValidationErrors('idempotency_key');

        $this->assertSame('16.25', $stock->fresh()->quantity);
        $this->assertSame('3.00', $stock->fresh()->reserved_quantity);
        $this->assertSame('5.00', $stock->fresh()->reorder_level);
        $this->assertDatabaseCount('warehouse_receipts', 1);
        $this->assertDatabaseCount('warehouse_receipt_items', 1);
        $this->assertDatabaseCount('stock_movements', 1);
        $this->assertDatabaseHas('stock_movements', ['type' => 'warehouse_in', 'product_id' => $this->product->id, 'quantity' => 4.25]);
        $this->assertSame(0, FranchiseInventory::count());

        $this->getJson('/api/v1/staff/warehouse-stock')->assertOk()
            ->assertJsonPath('data.0.physical_on_hand', 16.25)
            ->assertJsonPath('data.0.available_quantity', 13.25);
        $this->getJson(self::API.'?source=local_purchase')->assertOk()->assertJsonCount(0, 'data');
        $this->getJson(self::API.'?source=import')->assertOk()->assertJsonPath('data.0.id', $id);
        $this->getJson(self::API.'/'.$id)->assertOk()->assertJsonPath('data.items.0.accepted_quantity', '4.25');
    }

    public function test_unaccepted_stock_and_invalid_receipts_have_no_stock_effect(): void
    {
        Sanctum::actingAs($this->warehouse);
        $payload = $this->payload();
        $payload['items'][0]['accepted_quantity'] = 8;
        $this->postJson(self::API, $payload)->assertUnprocessable()->assertJsonValidationErrors('items.0.accepted_quantity');

        $payload['items'][0]['accepted_quantity'] = 0;
        $this->postJson(self::API, $payload)->assertUnprocessable()->assertJsonValidationErrors('items.0.notes');
        $payload['items'][0]['notes'] = 'Shipment arrived damaged';
        $this->postJson(self::API, $payload)->assertCreated()->assertJsonPath('data.total_accepted_quantity', '0.00');

        $this->assertDatabaseCount('warehouse_receipts', 1);
        $this->assertDatabaseCount('warehouse_inventories', 0);
        $this->assertDatabaseCount('stock_movements', 0);
    }

    public function test_web_local_receipt_is_available_in_api_and_only_admin_can_reverse_unused_stock(): void
    {
        $this->actingAs($this->warehouse);
        $this->get('/staff/inventory')->assertOk()->assertSee('Stock In')->assertSee('Physical on hand');
        $this->get('/staff/warehouse-receipts/create')->assertOk()->assertSee('Confirm and post receipt');
        $this->post('/staff/warehouse-receipts', $this->payload('local_purchase'))->assertSessionHasNoErrors()->assertRedirect();
        $receipt = WarehouseReceipt::sole();
        $details = '/staff/warehouse-receipts/'.$receipt->id;
        $this->get($details)->assertOk()->assertSee('Local Purchase')->assertSee('LOT-A');
        $this->get('/staff/warehouse-receipts?source=local_purchase')->assertOk()->assertSee($receipt->receipt_number);
        $this->post($details.'/reverse', ['reason' => 'Count correction'])->assertForbidden();
        Sanctum::actingAs($this->warehouse);
        $this->getJson(self::API.'/'.$receipt->id)->assertOk()->assertJsonPath('data.source', 'local_purchase');

        $admin = $this->userWithRole('System Administrator');
        $this->actingAs($admin, 'web');
        $this->post($details.'/reverse', ['reason' => 'Count correction'])->assertRedirect()->assertSessionHasNoErrors();
        $this->post($details.'/reverse', ['reason' => 'Repeat attempt'])->assertRedirect()->assertSessionHasNoErrors();
        $this->get($details)->assertOk()->assertSee('Count correction')->assertSee('Reversed');
        $this->assertDatabaseHas('warehouse_receipts', ['id' => $receipt->id, 'reversal_reason' => 'Count correction', 'reversed_by' => $admin->id]);
        $this->assertDatabaseHas('warehouse_inventories', ['product_id' => $this->product->id, 'quantity' => 0]);
        $this->assertDatabaseCount('stock_movements', 2);
    }

    public function test_lots_allocate_first_expiring_stock_and_cannot_be_reversed_when_already_allocated(): void
    {
        Sanctum::actingAs($this->warehouse);
        $later = $this->payload();
        $later['items'][0]['batch_number'] = 'LATER';
        $later['items'][0]['expires_at'] = today()->addDays(45)->toDateString();
        $this->postJson(self::API, $later)->assertCreated();
        $earlier = $this->payload();
        $earlier['items'][0]['batch_number'] = 'EARLY';
        $earlier['items'][0]['expires_at'] = today()->addDays(15)->toDateString();
        $id = $this->postJson(self::API, $earlier)->assertCreated()->json('data.id');

        $allocation = DB::transaction(function (): array {
            $stock = WarehouseInventory::where('product_id', $this->product->id)->lockForUpdate()->firstOrFail();
            $stock->update(['reserved_quantity' => 6]);

            return WarehouseReceiptService::deductLots($this->product->id, 6);
        });
        $this->assertSame(['EARLY', 'LATER'], array_column($allocation, 'batch'));
        $this->assertSame([5.0, 1.0], array_column($allocation, 'quantity'));
        $this->assertDatabaseHas('warehouse_receipt_items', ['batch_number' => 'EARLY', 'remaining_quantity' => 0]);
        $this->assertDatabaseHas('warehouse_receipt_items', ['batch_number' => 'LATER', 'remaining_quantity' => 4]);
        $this->getJson('/api/v1/operations/dashboard')->assertOk()
            ->assertJsonPath('data.expiring_batches.0.batch', 'LATER');

        $this->actingAs($this->userWithRole('System Administrator'), 'web');
        $this->post('/staff/warehouse-receipts/'.$id.'/reverse', ['reason' => 'Already used'])->assertSessionHasErrors('reason');
        $this->assertNull(WarehouseReceipt::findOrFail($id)->reversed_at);
    }

    public function test_staff_cannot_post_and_old_stock_adjustments_cannot_increase_stock_or_spend_reservations(): void
    {
        $staff = $this->userWithRole('Farmmantra Staff');
        Sanctum::actingAs($staff);
        $this->postJson(self::API, $this->payload())->assertForbidden();
        $this->getJson(self::API)->assertForbidden();
        $this->actingAs($staff, 'web');
        $this->get('/staff/warehouse-receipts/create')->assertForbidden();

        WarehouseInventory::create(['product_id' => $this->product->id, 'quantity' => 10, 'reserved_quantity' => 5, 'reorder_level' => 7]);
        Sanctum::actingAs($this->warehouse);
        $adjust = '/api/v1/staff/warehouse-stock';
        $product = ['product_id' => $this->product->id];
        $this->postJson($adjust, $product + ['quantity' => 11])->assertUnprocessable()->assertJsonValidationErrors('quantity');
        $this->postJson($adjust, $product + ['quantity' => 4, 'reason' => 'Count'])->assertUnprocessable()->assertJsonValidationErrors('quantity');
        $this->postJson($adjust, $product + ['quantity' => 9])->assertUnprocessable()->assertJsonValidationErrors('reason');
        $this->postJson($adjust, $product + ['quantity' => 9, 'reason' => 'Broken bottle'])->assertOk();
        $this->assertDatabaseHas('stock_movements', ['type' => 'adjustment', 'quantity' => -1, 'notes' => 'Broken bottle']);
        $this->assertDatabaseHas('warehouse_inventories', ['product_id' => $this->product->id, 'quantity' => 9, 'reserved_quantity' => 5, 'reorder_level' => 7]);
    }

    public function test_operational_data_reset_releases_open_reservations_and_preserves_inbound_audit(): void
    {
        Sanctum::actingAs($this->warehouse);
        $this->postJson(self::API, $this->payload())->assertCreated();
        $franchise = Franchise::create(['name' => 'Outlet', 'code' => 'OUTLET-A']);
        $order = Order::create([
            'order_number' => 'ORD-RESET-TEST', 'franchise_id' => $franchise->id,
            'status' => 'approved', 'inventory_reserved_at' => now(),
        ]);
        DB::transaction(function () use ($order): void {
            $stock = WarehouseInventory::where('product_id', $this->product->id)->lockForUpdate()->firstOrFail();
            $stock->update(['reserved_quantity' => 3]);
            $lots = WarehouseReceiptService::deductLots($this->product->id, 3);
            $item = $order->items()->create(['product_id' => $this->product->id, 'quantity' => 3, 'unit_price' => 1500, 'subtotal' => 4500, 'status' => 'approved']);
            $item->forceFill(['dispatch_lot' => ['lots' => $lots]])->save();
        });

        app(BusinessResetService::class)->reset();

        $this->assertDatabaseCount('orders', 0);
        $this->assertDatabaseCount('warehouse_receipts', 1);
        $this->assertDatabaseHas('warehouse_inventories', ['product_id' => $this->product->id, 'quantity' => 5, 'reserved_quantity' => 0]);
        $this->assertDatabaseHas('warehouse_receipt_items', ['batch_number' => 'LOT-A', 'remaining_quantity' => 5]);
        $this->assertDatabaseHas('stock_movements', ['type' => 'warehouse_in', 'quantity' => 5]);
    }

    private function userWithRole(string $name): User
    {
        $role = Role::firstOrCreate(['name' => $name], ['guard_name' => 'web']);

        return User::factory()->create(['role_id' => $role->id, 'is_active' => true]);
    }

    private function payload(string $source = 'import'): array
    {
        return [
            'source' => $source,
            'supplier' => 'Farm Supply Ltd',
            'reference' => 'INV-42',
            'received_at' => today()->toDateString(),
            'idempotency_key' => (string) Str::uuid(),
            'items' => [[
                'product_id' => $this->product->id,
                'batch_number' => 'LOT-A',
                'manufactured_at' => today()->subDays(30)->toDateString(),
                'received_quantity' => 5,
                'accepted_quantity' => 5,
                'unit_cost' => 1200,
            ]],
        ];
    }
}

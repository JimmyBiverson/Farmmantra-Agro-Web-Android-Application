<?php

namespace Tests\Feature;

use App\Models\Category;
use App\Models\Franchise;
use App\Models\Order;
use App\Models\PaymentSubmission;
use App\Models\Product;
use App\Models\Role;
use App\Models\StockReceipt;
use App\Models\User;
use App\Models\WarehouseInventory;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class FranchiseOrderAndPaymentTest extends TestCase
{
    use RefreshDatabase;

    protected User $adminUser;

    protected User $staffUser;

    protected User $warehouseUser;

    protected User $financeUser;

    protected User $franchiseUser;

    protected Franchise $franchise;

    protected Product $product;

    protected Role $adminRole;

    protected Role $staffRole;

    protected Role $financeRole;

    protected Role $franchiseRole;

    protected function setUp(): void
    {
        parent::setUp();

        // Create roles
        $this->adminRole = Role::create(['name' => 'System Administrator', 'guard_name' => 'web']);
        $this->staffRole = Role::create(['name' => 'Farmmantra Staff', 'guard_name' => 'web']);
        $this->financeRole = Role::create(['name' => 'Finance Department', 'guard_name' => 'web']);
        $this->franchiseRole = Role::create(['name' => 'Franchise Partner', 'guard_name' => 'web']);
        $warehouseRole = Role::create(['name' => 'Warehouse', 'guard_name' => 'web']);
        $this->warehouseUser = User::create([
            'name' => 'Warehouse User',
            'email' => 'warehouse@test.com',
            'password' => bcrypt('password'),
            'role_id' => $warehouseRole->id,
            'is_active' => true,
        ]);

        // Create franchise
        $this->franchise = Franchise::create([
            'name' => 'Kampala Franchise Test',
            'code' => 'FRN-TEST-1',
            'credit_limit' => 1000000.00, // 1,000,000 Limit
            'account_balance' => 0.00,
            'is_active' => true,
        ]);

        // Create users
        $this->adminUser = User::create([
            'name' => 'Admin User',
            'email' => 'admin@test.com',
            'password' => bcrypt('password'),
            'role_id' => $this->adminRole->id,
            'is_active' => true,
        ]);

        $this->staffUser = User::create([
            'name' => 'Staff User',
            'email' => 'staff@test.com',
            'password' => bcrypt('password'),
            'role_id' => $this->staffRole->id,
            'is_active' => true,
        ]);

        $this->financeUser = User::create([
            'name' => 'Finance User',
            'email' => 'finance@test.com',
            'password' => bcrypt('password'),
            'role_id' => $this->financeRole->id,
            'is_active' => true,
        ]);

        $this->franchiseUser = User::create([
            'name' => 'Franchise Partner',
            'email' => 'franchise@test.com',
            'password' => bcrypt('password'),
            'role_id' => $this->franchiseRole->id,
            'franchise_id' => $this->franchise->id,
            'is_active' => true,
            'terms_accepted_at' => now(),
            'terms_version' => 1,
        ]);

        // Create category and product
        $category = Category::create([
            'name' => 'Herbicides',
            'slug' => 'herbicides',
        ]);

        $this->product = Product::create([
            'name' => 'Roundup Test',
            'sku' => 'HERB-TEST-1',
            'category_id' => $category->id,
            'standard_price' => 50000.00,
            'selling_price' => 50000.00,
            'is_active' => true,
        ]);

        // Add warehouse stock
        WarehouseInventory::create([
            'product_id' => $this->product->id,
            'quantity' => 100,
            'reorder_level' => 10,
        ]);
    }

    public function test_franchise_credit_limit_validation(): void
    {
        Sanctum::actingAs($this->franchiseUser);

        // Attempting to place an order that exceeds the credit limit (qty = 21 * 50k = 1.05M > 1M limit)
        $response = $this->postJson('/api/franchise/orders', [
            'items' => [
                [
                    'product_id' => $this->product->id,
                    'quantity' => 21,
                ],
            ],
            'notes' => 'Oversized order',
        ]);

        $response->assertStatus(422)
            ->assertJsonValidationErrors(['order']);

        // Placing an order within credit limit (qty = 10 * 50k = 500k)
        $response = $this->postJson('/api/franchise/orders', [
            'items' => [
                [
                    'product_id' => $this->product->id,
                    'quantity' => 10,
                ],
            ],
            'notes' => 'Normal order',
        ]);

        $response->assertStatus(201);
        $this->assertEquals(0.00, $this->franchise->fresh()->account_balance);
        $this->postJson('/api/franchise/orders', [
            'items' => [['product_id' => $this->product->id, 'quantity' => 11]],
        ])->assertUnprocessable()->assertJsonValidationErrors('order');
        $this->postJson('/api/franchise/orders', [
            'payment_terms' => 'cash',
            'items' => [['product_id' => $this->product->id, 'quantity' => 11]],
        ])->assertCreated();

        $this->getJson('/api/v1/operations/dashboard')->assertOk()
            ->assertJsonPath('data.committed_credit', 500000)
            ->assertJsonPath('data.available_credit', 500000);

        Sanctum::actingAs($this->financeUser);
        $this->getJson('/api/finance/dashboard')->assertOk()
            ->assertJsonPath('data.outstanding_by_franchise.0.committed_credit', 500000)
            ->assertJsonPath('data.outstanding_by_franchise.0.credit_exposure', 500000)
            ->assertJsonPath('data.outstanding_by_franchise.0.available_credit', 500000);
        $this->actingAs($this->financeUser)->get(route('web.dashboard'))->assertOk()
            ->assertSee('Franchise credit risk')
            ->assertSee('Open credit orders');
    }

    public function test_cash_dispatch_waits_for_full_matched_payment_and_preserves_stock(): void
    {
        $salesRole = Role::create(['name' => 'Sales Head', 'guard_name' => 'web']);
        $salesHead = User::factory()->create(['role_id' => $salesRole->id, 'is_active' => true]);
        $otherFranchise = Franchise::create(['name' => 'Other franchise', 'code' => 'OTHER-CASH', 'is_active' => true]);
        $otherPartner = User::factory()->create([
            'role_id' => $this->franchiseRole->id,
            'franchise_id' => $otherFranchise->id,
            'is_active' => true,
            'terms_accepted_at' => now(),
            'terms_version' => 1,
        ]);

        Sanctum::actingAs($this->franchiseUser);
        $orderId = $this->postJson('/api/v1/franchise/orders', [
            'payment_terms' => 'cash',
            'items' => [['product_id' => $this->product->id, 'quantity' => 2]],
        ])->assertCreated()->json('data.id');
        $order = Order::findOrFail($orderId);
        $this->assertEquals(100000, $order->total_amount);
        Sanctum::actingAs($salesHead);
        $this->postJson("/api/v1/operations/orders/{$orderId}/review", ['approve' => true, 'notes' => 'Sales approved'])->assertOk();
        $this->actingAs($this->adminUser, 'web')->postJson("/workspace/data/orders/{$orderId}/review", [
            'approve' => true,
            'notes' => 'Admin approved',
        ])->assertOk();
        Sanctum::actingAs($this->warehouseUser);
        $this->postJson("/api/v1/staff/orders/{$orderId}/approve", [
            'expected_delivery_date' => now()->addDays(5)->toDateString(),
        ])->assertOk()
            ->assertJsonPath('data.fulfillment_status', 'awaiting_payment')
            ->assertJsonPath('data.can_dispatch', false)
            ->assertJsonPath('data.cash_payment_remaining', 100000);

        foreach ([[null, 50000], [$orderId, 40000], [$orderId, 60000]] as $index => [$linkedOrder, $amount]) {
            Sanctum::actingAs($this->franchiseUser);
            $paymentId = $this->postJson('/api/v1/franchise/payments', [
                'amount' => $amount,
                'order_id' => $linkedOrder,
                'payment_method' => 'bank_transfer',
                'transaction_reference' => 'CASH-'.$index,
            ])->assertCreated()->json('data.id');
            $paidInFull = $index === 2;
            if ($paidInFull) {
                $this->actingAs($this->financeUser, 'web')->from(route('web.finance.payments'))
                    ->post(route('web.finance.payments.accept', $paymentId), ['verified_amount' => $amount])
                    ->assertRedirect(route('web.finance.payments'))->assertSessionHas('success');
            } else {
                Sanctum::actingAs($this->financeUser);
                $this->postJson("/api/v1/finance/payments/{$paymentId}/verify", ['verified_amount' => $amount])->assertOk();
                $this->postJson("/api/v1/finance/payments/{$paymentId}/accept")->assertOk();
            }
            $payment = PaymentSubmission::findOrFail($paymentId);
            $this->assertEquals($this->financeUser->id, $payment->accepted_by);
            $this->assertNotNull($payment->acceptance_signature);

            Sanctum::actingAs($this->warehouseUser);
            $this->getJson("/api/v1/staff/orders/{$orderId}")->assertOk()
                ->assertJsonPath('data.fulfillment_status', $paidInFull ? 'ready_for_dispatch' : 'awaiting_payment')
                ->assertJsonPath('data.can_dispatch', $paidInFull)
                ->assertJsonPath('data.cash_payment_remaining', [100000, 60000, 0][$index]);
            $this->assertSame($paidInFull, Order::readyToDispatch()->whereKey($orderId)->exists());
            if (! $paidInFull) {
                $this->postJson("/api/v1/staff/orders/{$orderId}/dispatch", ['dispatch_means' => 'truck'])->assertUnprocessable();
                $this->assertEquals(100, WarehouseInventory::firstOrFail()->quantity);
                $this->assertEquals(2, WarehouseInventory::firstOrFail()->reserved_quantity);
            }
        }
        Sanctum::actingAs($this->staffUser);
        $this->getJson("/api/v1/staff/orders/{$orderId}")->assertOk();
        $this->postJson("/api/v1/staff/orders/{$orderId}/dispatch", ['dispatch_means' => 'truck'])->assertForbidden();
        $this->actingAs($this->warehouseUser, 'web')->from(route('web.staff.orders'))
            ->post(route('web.ops.orders.dispatch', $orderId), ['dispatch_means' => 'truck', 'dispatch_vehicle' => 'UBA 123X'])
            ->assertRedirect(route('web.staff.orders'))->assertSessionHas('success');
        Sanctum::actingAs($this->warehouseUser);
        $this->getJson("/api/v1/staff/orders/{$orderId}")->assertOk()
            ->assertJsonPath('data.fulfillment_status', 'in_transit')
            ->assertJsonPath('data.settlement_status', 'settled')
            ->assertJsonPath('data.dispatch_vehicle', 'UBA 123X');
        $this->assertEquals(98, WarehouseInventory::firstOrFail()->quantity);
        $this->assertEquals(0, WarehouseInventory::firstOrFail()->reserved_quantity);

        $this->postJson("/api/v1/staff/orders/{$orderId}/mark-delivered")->assertOk()
            ->assertJsonPath('data.fulfillment_status', 'arrived')
            ->assertJsonPath('data.next_action', 'confirm_receipt');

        Sanctum::actingAs($this->franchiseUser);
        $this->getJson("/api/v1/franchise/orders/{$orderId}")->assertOk()
            ->assertJsonPath('data.arrival_reported_by_user.id', $this->warehouseUser->id)
            ->assertJsonStructure(['data' => ['arrived_at']]);
        $this->postJson("/api/v1/franchise/orders/{$orderId}/confirm-delivery", ['accept_terms' => true])->assertOk()
            ->assertJsonPath('data.fulfillment_status', 'received')
            ->assertJsonPath('data.settlement_status', 'settled');
        $order->refresh();
        $this->assertNotNull($order->closed_at);
        $this->assertNotNull($order->approval_signature);
        $this->assertNotNull($order->dispatch_signature);
        $this->assertNotNull($order->delivery_signature);
        $receipt = StockReceipt::where('order_id', $orderId)->sole();
        $this->assertSame($order->delivery_signature, $receipt->signature_number);
        $this->assertEquals($this->franchiseUser->id, $receipt->received_by);
        $this->assertDatabaseHas('franchise_inventories', [
            'franchise_id' => $this->franchise->id,
            'product_id' => $this->product->id,
            'quantity' => 2,
        ]);

        $this->actingAs($this->franchiseUser, 'web')->get(route('web.franchise.orders'))->assertOk()->assertSee($order->order_number);
        $franchiseTitles = $this->franchiseUser->notifications()->get()->pluck('data.title');
        $this->assertContains('Ready for Delivery — '.$order->order_number, $franchiseTitles);
        $this->assertContains('Arrived — '.$order->order_number, $franchiseTitles);
        $this->assertContains('Delivery Accepted — '.$order->order_number, $this->adminUser->notifications()->get()->pluck('data.title'));

        Sanctum::actingAs($otherPartner);
        $this->getJson("/api/v1/franchise/orders/{$orderId}")->assertForbidden();
        $this->actingAs($otherPartner, 'web')->get(route('web.franchise.orders'))->assertOk()->assertDontSee($order->order_number);
        $this->assertFalse($otherPartner->notifications()->exists());
    }

    public function test_delivery_increases_outstanding_balance_and_payment_reduces_it(): void
    {
        // 1. Franchise places an order for 10 items (value = 500,000)
        Sanctum::actingAs($this->franchiseUser);
        $orderResponse = $this->postJson('/api/franchise/orders', [
            'items' => [
                [
                    'product_id' => $this->product->id,
                    'quantity' => 10,
                ],
            ],
            'notes' => 'Normal order',
        ]);

        $orderResponse->assertStatus(201);
        $order = Order::find($orderResponse->json('data.id'));
        $this->assertNotNull($order);

        // 2. Warehouse approves the order (sales staff only monitor)
        Sanctum::actingAs($this->staffUser);
        $this->postJson("/api/staff/orders/{$order->id}/approve", [
            'expected_delivery_date' => now()->addDays(5)->toDateString(),
        ])->assertStatus(403);
        Sanctum::actingAs($this->warehouseUser);
        $this->completeOrderReviews($order);
        $approveResponse = $this->postJson("/api/staff/orders/{$order->id}/approve", [
            'expected_delivery_date' => now()->addDays(5)->toDateString(),
            'notes' => 'Approved to dispatch',
        ]);

        $approveResponse->assertStatus(200)
            ->assertJsonPath('data.fulfillment_status', 'ready_for_dispatch')
            ->assertJsonPath('data.can_dispatch', true)
            ->assertJsonPath('data.settlement_status', 'unpaid');

        // Verify stock receipt created
        $stockReceipt = StockReceipt::where('order_id', $order->id)->first();
        $this->assertNotNull($stockReceipt);
        $this->assertEquals('pending', $stockReceipt->status);
        $this->assertEquals(0.00, $this->franchise->fresh()->account_balance);

        // 3. Warehouse dispatches (credit order: no prepayment needed)
        $this->postJson("/api/staff/orders/{$order->id}/dispatch", [
            'dispatch_means' => 'truck',
            'dispatch_vehicle' => 'UBA 123X',
        ])->assertStatus(200);

        // 4. Franchise accepts the delivery (terms must be accepted)
        Sanctum::actingAs($this->franchiseUser);
        $receiptItem = $stockReceipt->items->first();
        $this->postJson("/api/franchise/stock-receipts/{$stockReceipt->id}/confirm", [
            'items' => [['stock_receipt_item_id' => $receiptItem->id, 'received_quantity' => 10]],
        ])->assertStatus(422)->assertJsonValidationErrors('accept_terms');
        $confirmResponse = $this->postJson("/api/franchise/stock-receipts/{$stockReceipt->id}/confirm", [
            'items' => [
                [
                    'stock_receipt_item_id' => $receiptItem->id,
                    'received_quantity' => 10,
                ],
            ],
            'accept_terms' => true,
            'notes' => 'All items received intact',
        ]);

        $confirmResponse->assertStatus(200);

        // Verify outstanding balance has increased by 500,000
        $this->assertEquals(500000.00, (float) $this->franchise->fresh()->account_balance);

        // 4. Franchise submits a payment of 300,000
        $submitPaymentResponse = $this->postJson('/api/franchise/payments', [
            'amount' => 300000.00,
            'payment_method' => 'bank_transfer',
            'transaction_reference' => 'TXN123456',
            'bank_name' => 'Centenary Bank',
            'notes' => 'Part payment',
        ]);

        $submitPaymentResponse->assertStatus(201);
        $payment = PaymentSubmission::find($submitPaymentResponse->json('data.id'));

        // Outstanding balance should only update after payment acceptance
        $this->assertEquals(500000.00, (float) $this->franchise->fresh()->account_balance);

        // 5. Finance verifies the payment
        Sanctum::actingAs($this->financeUser);
        $verifyResponse = $this->postJson("/api/finance/payments/{$payment->id}/verify", [
            'verified_amount' => 300000.00,
            'finance_notes' => 'Verified against bank bank statement',
        ]);

        $verifyResponse->assertStatus(200);
        $this->assertEquals(500000.00, (float) $this->franchise->fresh()->account_balance);

        // 6. Finance accepts the payment
        $acceptResponse = $this->postJson("/api/finance/payments/{$payment->id}/accept");

        $acceptResponse->assertStatus(200);

        // Verify outstanding balance has decreased by 300,000 to become 200,000
        $this->assertEquals(200000.00, (float) $this->franchise->fresh()->account_balance);
    }
}

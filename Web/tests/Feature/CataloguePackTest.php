<?php

namespace Tests\Feature;

use App\Models\Category;
use App\Models\Customer;
use App\Models\District;
use App\Models\Franchise;
use App\Models\Product;
use App\Models\Role;
use App\Models\User;
use Database\Seeders\ClientPackSkuSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class CataloguePackTest extends TestCase
{
    use RefreshDatabase;

    public function test_same_trade_name_has_independent_skus_and_order_labels_remain_historical(): void
    {
        $this->withoutVite();
        $franchise = Franchise::create(['name' => 'Test outlet', 'code' => 'PACK-TEST', 'is_active' => true]);
        $partner = User::factory()->create([
            'role_id' => $this->role('Franchise Partner')->id,
            'franchise_id' => $franchise->id,
            'is_active' => true,
            'terms_version' => 1,
            'terms_accepted_at' => now(),
        ]);
        $category = Category::create(['name' => 'Test products', 'slug' => 'test-products']);
        $image = 'https://example.test/test-pack-photo.jpg';
        $base = [
            'trade_name' => 'Trade Sunrise',
            'category_id' => $category->id,
            'unit_of_measure' => 'Pieces',
            'image' => $image,
        ];
        $small = Product::create($base + ['name' => 'Small pack', 'sku' => 'PK-ONE', 'pack_size' => '1 LTR', 'standard_price' => 11000]);
        $large = Product::create($base + ['name' => 'Large pack', 'sku' => 'PK-TWO', 'pack_size' => '2 LTR', 'standard_price' => 19500]);

        $this->actingAs($partner, 'sanctum')->getJson('/api/v1/products?search=Trade+Sunrise')
            ->assertOk()->assertJsonCount(2, 'data');
        $order = $this->postJson('/api/v1/franchise/orders', [
            'payment_terms' => 'cash',
            'items' => [
                ['product_id' => $small->id, 'quantity' => 2],
                ['product_id' => $large->id, 'quantity' => 1],
            ],
        ])->assertCreated()
            ->assertJsonPath('data.items.0.catalogue_snapshot.pack_size', '1 LTR')
            ->assertJsonPath('data.items.1.catalogue_snapshot.sku', 'PK-TWO');
        $this->assertEquals(41500, $order->json('data.total_amount'));

        $small->update(['trade_name' => 'New name', 'pack_size' => '900 ML', 'standard_price' => 15000]);
        $this->assertNotNull($small->fresh()->price_changed_at);
        $this->getJson('/api/v1/franchise/orders/'.$order->json('data.id'))
            ->assertOk()->assertJsonPath('data.items.0.catalogue_snapshot.trade_name', 'Trade Sunrise')
            ->assertJsonPath('data.items.0.catalogue_snapshot.pack_size', '1 LTR');
        $this->actingAs($partner, 'web')->get(route('web.franchise.orders'))
            ->assertOk()->assertSee('PK-ONE')->assertSee('1 LTR')->assertSee('11,000.00')->assertDontSee($image);
        $this->get(route('web.franchise.products', ['q' => 'Trade Sunrise']))
            ->assertOk()->assertSee('PK-TWO')->assertDontSee('PK-ONE')->assertSee($image);
    }

    public function test_client_catalogue_import_is_idempotent_and_requires_prices_before_activation(): void
    {
        $this->seed(ClientPackSkuSeeder::class);
        $this->assertDatabaseCount('products', 32);
        $draft = Product::where('sku', 'HRB-ROU-001L')->sole();
        $this->assertSame('ROUTHLESS', $draft->trade_name);
        $this->assertSame('1 LTR', $draft->pack_size);
        $this->assertFalse($draft->is_active);

        $admin = User::factory()->create(['role_id' => $this->role('System Administrator')->id, 'is_active' => true]);
        $this->actingAs($admin, 'sanctum')->putJson('/api/v1/admin/products/'.$draft->id, ['is_active' => true])
            ->assertUnprocessable()->assertJsonValidationErrors('standard_price');
        $draft->update(['standard_price' => 11000, 'selling_price' => 11500, 'farmer_price' => 14000, 'is_active' => true]);
        $this->seed(ClientPackSkuSeeder::class);

        $draft->refresh();
        $this->assertDatabaseCount('products', 32);
        $this->assertTrue($draft->is_active);
        $this->assertFalse($draft->needs_pricing);
        $this->assertEquals(11000, $draft->standard_price);
    }

    public function test_admin_can_register_a_customer_and_create_a_linked_franchise_login(): void
    {
        $franchise = Franchise::create(['name' => 'Customer outlet', 'code' => 'CUSTOMER-ACCOUNT', 'is_active' => true]);
        $admin = User::factory()->create(['role_id' => $this->role('System Administrator')->id, 'is_active' => true]);
        $district = District::create(['name' => 'Login test district']);
        $password = 'customer-password-test';
        $command = [
            'name' => 'New customer', 'customer_type' => 'retailer', 'district_id' => $district->id,
            'franchise_id' => $franchise->id, 'email' => 'Customer@account.test',
            'create_franchise_login' => '1', 'password' => $password, 'password_confirmation' => $password,
            'role_id' => $admin->role_id,
        ];

        $this->actingAs($admin, 'web')->from(route('web.admin.customers'))->post(route('web.admin.customers.store'), $command)
            ->assertRedirectToRoute('web.admin.customers')->assertSessionHas('success');
        $customer = Customer::where('email', 'customer@account.test')->sole();
        $user = User::findOrFail($customer->portal_user_id);
        $this->assertTrue($user->isFranchisePartner());
        $this->assertEquals($franchise->id, $user->franchise_id);
        $this->assertTrue($user->needsToAcceptTerms());
        $this->postJson('/api/v1/login', ['email' => $user->email, 'password' => $password])->assertOk();
        $this->post(route('web.admin.customers.store'), $command)->assertSessionHasErrors('email');
        $this->assertDatabaseCount('customers', 1);
    }

    private function role(string $name): Role
    {
        return Role::firstOrCreate(['name' => $name, 'guard_name' => 'web']);
    }
}

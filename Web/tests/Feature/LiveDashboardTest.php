<?php

namespace Tests\Feature;

use App\Models\Franchise;
use App\Models\OperationRequest;
use App\Models\Order;
use App\Models\PaymentSubmission;
use App\Models\Role;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Tests\TestCase;

class LiveDashboardTest extends TestCase
{
    use RefreshDatabase;

    public function test_live_dashboard_reads_new_sales_from_the_database(): void
    {
        $role = Role::create(['name' => 'System Administrator', 'guard_name' => 'web']);
        $user = User::factory()->create(['role_id' => $role->id, 'is_active' => true]);
        $franchise = Franchise::create(['name' => 'Live Partner', 'code' => 'LIVE', 'is_active' => true]);
        $this->actingAs($user)->getJson('/dashboard/live')->assertOk()->assertJsonStructure(['html', 'updated_at']);
        $this->sale($franchise, '123456.00');
        $response = $this->getJson('/dashboard/live')->assertOk();
        $this->assertStringContainsString('123,456', $response->json('html'));
    }

    public function test_live_franchise_dashboard_does_not_include_another_partners_sales(): void
    {
        $role = Role::create(['name' => 'Franchise Partner', 'guard_name' => 'web']);
        $own = Franchise::create(['name' => 'Own Partner', 'code' => 'OWN', 'is_active' => true]);
        $other = Franchise::create(['name' => 'Other Partner', 'code' => 'OTHER', 'is_active' => true]);
        $user = User::factory()->create(['role_id' => $role->id, 'franchise_id' => $own->id, 'is_active' => true, 'terms_accepted_at' => now(), 'terms_version' => 1]);
        $this->sale($own, '123456.00');
        $this->sale($other, '987654.00');
        $response = $this->actingAs($user)->getJson('/dashboard/live')->assertOk();
        $this->assertStringContainsString('123,456', $response->json('html'));
        $this->assertStringNotContainsString('987,654', $response->json('html'));
    }

    public function test_admin_dashboard_links_live_financial_and_pipeline_metrics_to_their_workflows(): void
    {
        $this->travelTo(now()->startOfMonth()->addDays(20)->setHour(15));
        $role = Role::create(['name' => 'System Administrator', 'guard_name' => 'web']);
        $user = User::factory()->create(['role_id' => $role->id, 'is_active' => true]);
        $franchise = Franchise::create(['name' => 'Dashboard Partner', 'code' => 'DASH', 'is_active' => true]);
        Order::create(['order_number' => 'READY-DASH', 'franchise_id' => $franchise->id, 'status' => 'approved', 'payment_terms' => 'credit']);
        Order::create(['order_number' => 'WAITING-DASH', 'franchise_id' => $franchise->id, 'status' => 'approved', 'payment_terms' => 'cash', 'total_amount' => 50000]);
        $owing = Order::create(['order_number' => 'OWING-DASH', 'franchise_id' => $franchise->id, 'status' => 'delivered', 'received_at' => now()->subDays(16), 'total_amount' => 99000, 'received_amount' => 75000, 'amount_paid' => 10000]);
        PaymentSubmission::create(['payment_number' => 'PAY-DASH', 'franchise_id' => $franchise->id, 'status' => 'accepted', 'accepted_at' => now(), 'amount' => 81500, 'verified_amount' => 80000]);
        foreach ([['budget', 'recorded', 100000], ['expense', 'approved', 35000], ['expense', 'submitted', 20000]] as [$type, $status, $amount]) {
            OperationRequest::create(['number' => 'DASH-'.$type.'-'.$status, 'type' => $type, 'status' => $status, 'user_id' => $user->id, 'title' => 'Dashboard '.$type, 'amount' => $amount, 'entry_date' => today(), 'details' => []]);
        }

        $dashboard = $this->actingAs($user)->get(route('web.dashboard'))
            ->assertOk()
            ->assertSee('Payments and receivables')
            ->assertSee('Operations pipeline')
            ->assertSee(route('web.staff.orders', ['ready' => 1]))
            ->assertSee(route('web.workspace.export', ['report' => 'sales']))
            ->viewData('dashboard');
        $revision = $dashboard['priority_alerts']['overdue-payment']['revision'];
        $this->assertSame(
            now()->subDays(16)->toIso8601String(),
            $dashboard['priority_alerts']['overdue-payment']['latest_at'],
        );

        $html = $this->getJson(route('web.dashboard.live'))->assertOk()->json('html');
        $this->assertStringContainsString('80,000', $html);
        $this->assertStringContainsString('65,000', $html);
        $this->assertStringContainsString('35%', $html);
        $this->assertStringContainsString('data-admin-alert="overdue-payment" data-revision="'.$revision.'"', $html);
        $this->assertStringNotContainsString('55,000', $html);
        $owing->update(['amount_paid' => 20000]);
        $html = $this->getJson(route('web.dashboard.live'))->assertOk()->json('html');
        $this->assertStringNotContainsString('data-revision="'.$revision.'"', $html);
        $this->assertStringContainsString('55,000', $html);
        $this->get(route('web.staff.orders', ['ready' => 1]))
            ->assertOk()
            ->assertSee('READY-DASH')
            ->assertDontSee('WAITING-DASH');
    }

    private function sale(Franchise $franchise, string $amount): void
    {
        DB::table('sales')->insert(['sale_number' => 'LIVE-'.$franchise->id, 'franchise_id' => $franchise->id, 'total_amount' => $amount, 'final_amount' => $amount, 'sale_date' => now()->toDateString(), 'created_at' => now(), 'updated_at' => now()]);
    }
}

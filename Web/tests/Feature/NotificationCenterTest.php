<?php

namespace Tests\Feature;

use App\Models\Category;
use App\Models\Franchise;
use App\Models\Product;
use App\Models\Role;
use App\Models\User;
use App\Notifications\DeliverUserNotification;
use App\Notifications\GeneralNotification;
use App\Services\FcmService;
use App\Services\NotificationService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Queue;
use Tests\TestCase;

class NotificationCenterTest extends TestCase
{
    use RefreshDatabase;

    public function test_notification_history_and_read_actions_are_scoped_to_the_recipient(): void
    {
        $role = Role::create(['name' => 'System Administrator', 'guard_name' => 'web']);
        $owner = User::factory()->create(['role_id' => $role->id, 'is_active' => true]);
        $other = User::factory()->create(['role_id' => $role->id, 'is_active' => true]);
        $owner->notify(new GeneralNotification('Order received', 'Review the new order', 'order'));
        $other->notify(new GeneralNotification('Private payment', 'Only another user should see this', 'payment'));
        $id = $owner->notifications()->first()->id;
        $otherId = $other->notifications()->first()->id;
        $this->actingAs($owner)->get('/notifications')->assertOk()->assertSee('Order received')->assertDontSee('Private payment');
        $this->getJson('/notifications/feed')->assertOk()->assertJsonPath('unread_count', 1)->assertJsonCount(1, 'notifications');
        $this->post('/notifications/'.$otherId.'/read')->assertNotFound();
        $this->post('/notifications/'.$id.'/read')->assertRedirect();
        $this->getJson('/notifications/feed')->assertJsonPath('unread_count', 0);
        $this->assertNull($other->notifications()->first()->read_at);
    }

    public function test_alert_reminders_repeat_after_ten_minutes_and_stop_when_seen(): void
    {
        Queue::fake([DeliverUserNotification::class]);
        $user = User::factory()->create(['is_active' => true, 'fcm_token' => 'android-token']);
        $other = User::factory()->create(['is_active' => true]);
        $this->freezeTime();

        NotificationService::send($user->id, 'Order arrived', 'Accept your delivery.', 'delivery', referenceId: 27);
        $alert = $user->unreadNotifications()->sole();
        Queue::assertPushed(DeliverUserNotification::class, fn ($job) => $job->notificationId === $alert->id && $job->reminderAt === null);

        $this->travel(9)->minutes();
        $this->artisan('farmmantra:notification-reminders')->assertSuccessful();
        Queue::assertPushed(DeliverUserNotification::class, 1);

        $this->travel(1)->minute();
        $this->artisan('farmmantra:notification-reminders')->assertSuccessful();
        $this->artisan('farmmantra:notification-reminders')->assertSuccessful();
        Queue::assertPushed(DeliverUserNotification::class, 2);
        $this->assertNotNull($alert->fresh()->reminder_sent_at);
        $this->assertSame(1, $user->unreadNotifications()->count());

        $messaging = \Mockery::mock(FcmService::class);
        $messaging->shouldReceive('send')->once()->with(
            'android-token',
            'Order arrived',
            'Accept your delivery.',
            \Mockery::on(fn (array $payload) => $payload['notification_id'] === $alert->id
                && $payload['reference_id'] === 27
                && $payload['unread_count'] === 1
                && $payload['is_reminder'] === '1'),
        )->andReturn(true);
        $due = new DeliverUserNotification($user->id, $alert->id, now()->toIso8601String());
        $due->handle($messaging);
        (new DeliverUserNotification($user->id, $alert->id, now()->subMinutes(10)->toIso8601String()))->handle($messaging);

        $this->actingAs($other, 'sanctum')->postJson('/api/v1/notifications/seen', ['notification_id' => $alert->id])->assertOk();
        $this->assertNotNull($alert->fresh()->remind_after);
        $this->actingAs($user, 'sanctum')->postJson('/api/v1/notifications/seen')->assertOk();
        $this->getJson('/api/v1/notifications/unread-count')->assertOk()->assertJsonPath('count', 1);
        $this->assertNull($alert->fresh()->remind_after);

        $due->handle($messaging);
        $this->travel(20)->minutes();
        $this->artisan('farmmantra:notification-reminders')->assertSuccessful();
        Queue::assertPushed(DeliverUserNotification::class, 2);
    }

    public function test_only_the_current_web_account_can_revoke_its_browser_token(): void
    {
        $role = Role::create(['name' => 'System Administrator', 'guard_name' => 'web']);
        $owner = User::factory()->create(['role_id' => $role->id, 'is_active' => true]);
        $other = User::factory()->create(['role_id' => $role->id, 'is_active' => true]);
        $token = ['token' => 'fixture-browser-token'];
        $this->actingAs($owner)->postJson('/notifications/push-token', $token)->assertOk();
        $this->actingAs($other)->deleteJson('/notifications/push-token', $token)->assertOk();
        $this->assertDatabaseHas('web_push_tokens', ['user_id' => $owner->id, ...$token]);
        $this->actingAs($owner)->deleteJson('/notifications/push-token', $token)->assertOk();
        $this->assertDatabaseMissing('web_push_tokens', $token);
    }

    public function test_push_uses_string_data_and_lets_each_client_present_the_alert_once(): void
    {
        config(['fcm.project_id' => 'test-farmmantra', 'fcm.service_account_path' => __FILE__]);
        Http::fake(['fcm.googleapis.com/*' => Http::response(['name' => 'message/test'])]);
        $service = new class extends FcmService
        {
            protected function loadServiceAccount(): void {}

            protected function accessToken(): string
            {
                return 'fixture-token';
            }
        };

        $this->assertTrue($service->send('device', 'Order approved', 'See your order.', [
            'unread_count' => 3, 'reference_id' => 7, 'route' => null,
        ]));
        Http::assertSent(function ($request) {
            $message = $request->data()['message'];

            return ! isset($message['notification'])
                && $message['android']['priority'] === 'HIGH'
                && $message['data']['unread_count'] === '3'
                && $message['data']['reference_id'] === '7'
                && ! array_key_exists('route', $message['data'])
                && $message['data']['body'] === 'See your order.'
                && $message['data']['message'] === $message['data']['body'];
        });
    }

    public function test_android_device_registration_transfers_between_accounts(): void
    {
        $user = User::factory()->create(['is_active' => true, 'fcm_token' => 'device']);
        $other = User::factory()->create(['is_active' => true]);
        $token = ['fcm_token' => 'device'];

        $this->actingAs($other, 'sanctum')->postJson('/api/v1/device-token', $token)->assertOk();
        $this->assertNull($user->fresh()->fcm_token);
        $this->assertSame('device', $other->fresh()->fcm_token);
        $this->actingAs($user, 'sanctum')->deleteJson('/api/v1/device-token', $token)->assertOk();
        $this->assertSame('device', $other->fresh()->fcm_token);
        $this->actingAs($other, 'sanctum')->deleteJson('/api/v1/device-token', $token)->assertOk();
        $this->assertNull($other->fresh()->fcm_token);
    }

    public function test_an_app_support_ticket_appears_in_the_admin_notification_center_only(): void
    {
        $role = Role::create(['name' => 'System Administrator', 'guard_name' => 'web']);
        $admin = User::factory()->create(['role_id' => $role->id, 'is_active' => true]);
        $author = User::factory()->create(['is_active' => true]);
        $unrelated = User::factory()->create(['is_active' => true]);

        $ticket = $this->actingAs($author, 'sanctum')->postJson('/api/v1/support-tickets', [
            'subject' => 'Delivery issue', 'category' => 'order', 'message' => 'Please review.',
        ])->assertCreated()->json('data.ticket_number');

        $this->assertFalse($author->notifications()->exists());
        $this->assertFalse($unrelated->notifications()->exists());
        $this->actingAs($admin, 'web')->getJson('/notifications/feed')->assertOk()
            ->assertJsonPath('unread_count', 1)
            ->assertJsonPath('notifications.0.title', 'Support ticket — '.$ticket);
    }

    public function test_web_admin_business_changes_reach_the_correct_mobile_inboxes(): void
    {
        $adminRole = Role::create(['name' => 'System Administrator', 'guard_name' => 'web']);
        $partnerRole = Role::create(['name' => 'Franchise Partner', 'guard_name' => 'web']);
        $admin = User::factory()->create(['role_id' => $adminRole->id, 'is_active' => true]);
        $first = Franchise::create(['name' => 'First outlet', 'code' => 'ALERT-1', 'credit_limit' => 100000, 'is_active' => true]);
        $second = Franchise::create(['name' => 'Second outlet', 'code' => 'ALERT-2', 'is_active' => true]);
        $inactive = Franchise::create(['name' => 'Disabled outlet', 'code' => 'ALERT-3', 'is_active' => false]);
        $partners = [];
        foreach ([$first, $second, $inactive] as $franchise) {
            $partners[] = User::factory()->create([
                'role_id' => $partnerRole->id,
                'franchise_id' => $franchise->id,
                'is_active' => true,
                'terms_version' => 1,
                'terms_accepted_at' => now(),
            ]);
        }

        $this->actingAs($admin, 'web');
        $franchiseData = [
            'id' => $first->id, 'name' => $first->name, 'code' => $first->code, 'credit_limit' => 150000,
        ];
        $this->post(route('web.admin.franchises.update'), $franchiseData)->assertRedirectToRoute('web.admin.franchises');
        $this->post(route('web.admin.franchises.update'), $franchiseData)->assertRedirectToRoute('web.admin.franchises');
        $this->assertEquals(150000, $first->fresh()->credit_limit);
        $this->assertSame(1, $partners[0]->unreadNotifications()->count());
        $this->assertFalse($partners[1]->notifications()->exists());

        $category = Category::create(['name' => 'Crop inputs', 'slug' => 'crop-inputs']);
        $productData = [
            'name' => 'Test product', 'sku' => 'ALERT-001', 'category_id' => $category->id,
            'unit_of_measure' => 'unit', 'standard_price' => 50000, 'selling_price' => 55000,
        ];
        $this->post(route('web.admin.products.store'), $productData)->assertRedirectToRoute('web.admin.products');
        $product = Product::where('sku', $productData['sku'])->sole();
        $priceUpdate = array_replace($productData, ['id' => $product->id, 'standard_price' => 51000]);
        $this->post(route('web.admin.products.update'), $priceUpdate)->assertRedirectToRoute('web.admin.products');
        $this->post(route('web.admin.products.update'), $priceUpdate)->assertRedirectToRoute('web.admin.products');
        $this->assertEquals(51000, $product->fresh()->standard_price);
        $this->from(route('web.admin.products'))->post(route('web.admin.priceSlabs.store'), [
            'product_id' => $product->id, 'min_qty' => 10, 'slab_price' => 49000,
        ])->assertRedirectToRoute('web.admin.products');

        $this->from(route('web.admin.terms'))->post(route('web.admin.terms.update'), [
            'terms' => 'Updated terms for franchise partners to review.',
            'require_reacceptance' => true,
            'dispatch_target_days' => 15,
        ])->assertRedirectToRoute('web.admin.terms');

        $this->actingAs($partners[0], 'sanctum')->getJson('/api/v1/notifications')
            ->assertOk()->assertJsonCount(5)
            ->assertJsonFragment(['title' => 'Franchise credit limit updated', 'reference_id' => $first->id])
            ->assertJsonFragment(['message' => 'The listing or pricing for Test product has changed. Open Products for the latest details.'])
            ->assertJsonFragment(['message' => 'Quantity pricing for Test product has changed. Open Products for the latest prices.'])
            ->assertJsonFragment(['title' => 'Farmmantra terms updated']);
        $this->actingAs($partners[1], 'web')->get('/notifications')->assertRedirectToRoute('web.terms.show');
        $this->post(route('web.terms.accept'), ['accept' => true, 'version' => 2])->assertRedirectToRoute('web.dashboard');
        $this->getJson('/notifications/feed')
            ->assertOk()->assertJsonPath('unread_count', 4)
            ->assertJsonFragment(['title' => 'Farmmantra terms updated'])
            ->assertJsonMissing(['title' => 'Franchise credit limit updated']);
        $this->assertTrue($partners[0]->fresh()->needsToAcceptTerms());
        $this->assertFalse($partners[2]->notifications()->exists());
        $this->assertFalse($admin->notifications()->exists());
    }
}

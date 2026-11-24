<?php

namespace Tests\Feature;

use App\Models\Role;
use App\Models\User;
use App\Notifications\DeliverUserNotification;
use App\Notifications\GeneralNotification;
use App\Services\FcmService;
use App\Services\NotificationService;
use Illuminate\Foundation\Testing\RefreshDatabase;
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
}

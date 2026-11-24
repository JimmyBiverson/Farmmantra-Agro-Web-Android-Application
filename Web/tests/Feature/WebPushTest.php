<?php

namespace Tests\Feature;

use App\Models\Role;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class WebPushTest extends TestCase
{
    use RefreshDatabase;

    public function test_web_push_worker_is_safe_with_no_firebase_configuration(): void
    {
        config(['fcm.web.vapid_key' => null]);

        $this->get(route('web.notifications.worker'))->assertOk()
            ->assertHeader('content-type', 'application/javascript; charset=UTF-8')
            ->assertDontSee('importScripts');
    }

    public function test_configured_worker_and_notification_center_expose_the_public_browser_contract(): void
    {
        config([
            'fcm.web.firebase' => [
                'apiKey' => 'test-public-firebase-key',
                'projectId' => 'test-farmmantra-web',
                'appId' => 'test-farmmantra-app',
                'messagingSenderId' => '1234567',
            ],
            'fcm.web.vapid_key' => 'test-public-vapid-key',
            'fcm.service_account_path' => 'not-a-public-config-value',
        ]);
        $this->get(route('web.notifications.worker'))->assertOk()
            ->assertHeader('content-type', 'application/javascript; charset=UTF-8')
            ->assertSee('test-public-firebase-key')
            ->assertSee('onBackgroundMessage')
            ->assertSee('notificationclick')
            ->assertDontSee('not-a-public-config-value');

        $role = Role::create(['name' => 'System Administrator', 'guard_name' => 'web']);
        $user = User::factory()->create(['role_id' => $role->id, 'is_active' => true]);
        $this->actingAs($user)->get(route('web.notifications'))->assertOk()
            ->assertSee('Enable browser alerts')
            ->assertSee('Mute website sound')
            ->assertSee('test-public-vapid-key')
            ->assertSee('data-fm-push-token', false)
            ->assertDontSee('not-a-public-config-value');
    }
}

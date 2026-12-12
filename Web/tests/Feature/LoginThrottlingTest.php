<?php

namespace Tests\Feature;

use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class LoginThrottlingTest extends TestCase
{
    use RefreshDatabase;

    public function test_account_limit_is_shared_between_web_and_android(): void
    {
        $credentials = ['email' => 'one@example.test', 'password' => 'invalid-password'];

        for ($attempt = 0; $attempt < 5; $attempt++) {
            $this->post('/login', $credentials)->assertRedirect()->assertSessionHasErrors('email');
            $this->postJson('/api/v1/login', $credentials)->assertUnprocessable();
        }

        $this->postJson('/api/v1/login', ['email' => 'ONE@example.test', 'password' => 'invalid-password'])
            ->assertTooManyRequests();
        $this->post('/login', ['email' => 'two@example.test', 'password' => 'invalid-password'])
            ->assertRedirect()->assertSessionHasErrors('email');
    }

    public function test_network_still_limits_attempts_spread_across_accounts(): void
    {
        for ($attempt = 0; $attempt < 60; $attempt++) {
            $this->postJson('/api/v1/login', ['email' => "account{$attempt}@example.test", 'password' => 'invalid-password'])
                ->assertUnprocessable();
        }

        $this->post('/login', ['email' => 'new@example.test', 'password' => 'invalid-password'])
            ->assertTooManyRequests();
    }
}

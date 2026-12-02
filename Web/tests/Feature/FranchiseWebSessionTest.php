<?php

namespace Tests\Feature;

use App\Models\Franchise;
use App\Models\Role;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Hash;
use PHPUnit\Framework\Attributes\DataProvider;
use Tests\TestCase;

class FranchiseWebSessionTest extends TestCase
{
    use RefreshDatabase;

    public static function protectedPages(): array
    {
        return [
            'HTML franchise orders' => ['/franchise/orders', false],
            'JSON workspace dashboard' => ['/workspace/data/dashboard', true],
        ];
    }

    #[DataProvider('protectedPages')]
    public function test_deactivating_a_franchise_ends_an_existing_web_session(string $path, bool $expectsJson): void
    {
        $this->withoutVite();
        $role = Role::firstOrCreate(['name' => 'Franchise Partner', 'guard_name' => 'web']);
        $franchise = Franchise::create([
            'name' => 'Franchise session test',
            'code' => 'FRANCHISE-SESSION',
            'is_active' => true,
        ]);
        $password = 'franchise-session-test-password';
        $partner = User::factory()->create([
            'role_id' => $role->id,
            'franchise_id' => $franchise->id,
            'password' => Hash::make($password),
            'is_active' => true,
            'terms_accepted_at' => now(),
            'terms_version' => 1,
        ]);

        $this->post('/login', ['email' => $partner->email, 'password' => $password])->assertRedirect('/dashboard');
        $headers = $expectsJson ? ['Accept' => 'application/json'] : [];
        $this->get($path, $headers)->assertOk();

        $franchise->update(['is_active' => false]);
        auth('web')->forgetUser();

        $response = $this->get($path, $headers);
        $message = 'Your franchise account has been deactivated.';
        if ($expectsJson) {
            $response->assertForbidden()->assertJsonPath('message', $message);
        } else {
            $response->assertRedirect('/login')->assertSessionHasErrors(['email' => $message]);
        }
        $this->assertGuest('web');
        $this->get('/franchise/orders')->assertRedirect('/login');
    }
}

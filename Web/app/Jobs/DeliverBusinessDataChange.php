<?php

namespace App\Jobs;

use App\Events\BusinessDataChanged;
use App\Models\User;
use App\Services\FcmService;
use Illuminate\Contracts\Queue\ShouldQueue;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Foundation\Queue\Queueable;
use Throwable;

class DeliverBusinessDataChange implements ShouldQueue
{
    use Queueable;

    public function __construct(
        private readonly string $area,
        private readonly ?int $franchiseId,
    ) {}

    public function handle(FcmService $push): void
    {
        $roles = match ($this->area) {
            'stock' => ['System Administrator', 'Warehouse', 'Farmmantra Staff', 'Operations Manager', 'Sales Head', 'Office Sales'],
            'orders' => ['System Administrator', 'Warehouse', 'Farmmantra Staff', 'Operations Manager', 'Sales Head', 'Finance Department', 'Office Sales'],
            'payments' => ['System Administrator', 'Finance Department', 'Operations Manager'],
        };

        User::query()->where('is_active', true)->where(function (Builder $audience) use ($roles): void {
            $audience->whereHas('role', fn (Builder $role) => $role->whereIn('name', $roles));
            if ($this->franchiseId) {
                $audience->orWhere(fn (Builder $members) => $members
                    ->where('franchise_id', $this->franchiseId)
                    ->whereHas('role', fn (Builder $role) => $role->where('name', 'Franchise Partner')));
            }
        })->select('id', 'fcm_token')->chunkById(50, function ($users) use ($push): void {
            try {
                event(new BusinessDataChanged($this->area, $users->modelKeys()));
            } catch (Throwable $error) {
                report($error);
            }

            foreach ($users as $user) {
                if ($user->fcm_token) {
                    $push->send($user->fcm_token, '', '', [
                        'type' => 'business_data_changed',
                        'area' => $this->area,
                        'workspace_user_id' => $user->id,
                    ], quiet: true);
                }
            }
        });
    }
}

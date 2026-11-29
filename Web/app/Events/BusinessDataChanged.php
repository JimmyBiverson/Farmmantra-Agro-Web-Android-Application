<?php

namespace App\Events;

use App\Jobs\DeliverBusinessDataChange;
use Illuminate\Broadcasting\PrivateChannel;
use Illuminate\Contracts\Broadcasting\ShouldBroadcastNow;
use Illuminate\Support\Facades\DB;
use Throwable;

class BusinessDataChanged implements ShouldBroadcastNow
{
    /** @param list<int> $userIds */
    public function __construct(
        private readonly string $area,
        private readonly array $userIds,
    ) {}

    public static function publish(string $area, ?int $franchiseId = null): void
    {
        DB::afterCommit(function () use ($area, $franchiseId): void {
            try {
                DeliverBusinessDataChange::dispatch($area, $franchiseId);
            } catch (Throwable $error) {
                report($error);
            }
        });
    }

    /** @return list<PrivateChannel> */
    public function broadcastOn(): array
    {
        return array_map(static fn (int $userId) => new PrivateChannel('App.Models.User.'.$userId), $this->userIds);
    }

    public function broadcastAs(): string
    {
        return 'business.data.changed';
    }

    /** @return array{area: string} */
    public function broadcastWith(): array
    {
        return ['area' => $this->area];
    }
}

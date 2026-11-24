<?php

namespace App\Console\Commands;

use App\Models\User;
use App\Notifications\DeliverUserNotification;
use Illuminate\Console\Command;
use Illuminate\Support\Facades\DB;

class SendNotificationReminders extends Command
{
    protected $signature = 'farmmantra:notification-reminders';

    protected $description = 'Repeat unseen Farmmantra alerts at ten-minute intervals';

    public function handle(): int
    {
        $now = now();
        $due = User::canReceiveNotifications()
            ->where(fn ($users) => $users->whereNotNull('fcm_token')
                ->orWhereExists(DB::table('web_push_tokens')->whereColumn('web_push_tokens.user_id', 'users.id')))
            ->whereHas('unreadNotifications', fn ($query) => $query->where('remind_after', '<=', $now));

        $due->select('id')->chunkById(100, function ($users) use ($now) {
            foreach ($users as $user) {
                DB::transaction(function () use ($user, $now) {
                    $pending = $user->unreadNotifications()
                        ->where('remind_after', '<=', $now)
                        ->orderByDesc('created_at')
                        ->orderByDesc('id');
                    $latest = (clone $pending)->lockForUpdate()->first(['id']);

                    if (! $latest) {
                        return;
                    }

                    // One popup per user per interval. The badge retains the full unread count.
                    $pending->reorder()->update(['remind_after' => $now->copy()->addMinutes(10)]);
                    $user->unreadNotifications()->whereKey($latest->id)
                        ->update(['reminder_sent_at' => $now]);
                    DeliverUserNotification::dispatch($user->id, $latest->id, $now->copy()->utc()->toIso8601String())->afterCommit();
                });
            }
        });

        return self::SUCCESS;
    }
}

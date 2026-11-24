<?php

namespace App\Notifications;

use App\Models\User;
use App\Services\FcmService;
use Illuminate\Contracts\Queue\ShouldQueue;
use Illuminate\Foundation\Queue\Queueable;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;

class DeliverUserNotification implements ShouldQueue
{
    use Queueable;

    public function __construct(public int $userId, public string $notificationId, public ?string $reminderAt = null) {}

    public function handle(FcmService $push): void
    {
        $user = User::canReceiveNotifications()->find($this->userId);
        $notification = $user?->unreadNotifications()->find($this->notificationId);

        if (! $notification) {
            return;
        }

        $reminder = $this->reminderAt !== null;
        $sentAt = $reminder ? Carbon::parse($this->reminderAt) : $notification->created_at;
        if ($sentAt->lt(now()->subMinutes(9)) || ($reminder && (
            ! $notification->remind_after
            || ! $notification->reminder_sent_at
            || ! $sentAt->equalTo(Carbon::parse($notification->reminder_sent_at))
        ))) {
            return;
        }

        $tokens = DB::table('web_push_tokens')->where('user_id', $user->id)->pluck('token');
        if ($tokens->isEmpty() && blank($user->fcm_token)) {
            return;
        }

        $title = $notification->data['title'] ?? 'Farmmantra';
        $body = $notification->data['message'] ?? '';
        $payload = [
            'notification_id' => $notification->id,
            'user_id' => $user->id,
            'type' => $notification->data['type'] ?? 'general',
            'route' => $notification->data['route'] ?? null,
            'reference_type' => $notification->data['reference_type'] ?? null,
            'reference_id' => $notification->data['reference_id'] ?? null,
            'unread_count' => $user->unreadNotifications()->count(),
            'is_reminder' => $reminder ? '1' : '0',
            'sent_at' => $sentAt->copy()->utc()->toIso8601String(),
            'created_at' => $notification->created_at->copy()->utc()->toIso8601String(),
            'url' => route('web.notifications', ['notification' => $notification->id], false),
        ];

        foreach ($tokens->prepend($user->fcm_token)->filter()->unique() as $token) {
            $push->send($token, $title, $body, $payload);
        }
    }
}

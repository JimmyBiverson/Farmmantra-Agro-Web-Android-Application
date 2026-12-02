<?php

namespace App\Services;

use App\Events\NewNotification;
use App\Models\User;
use App\Notifications\DeliverUserNotification;
use App\Notifications\GeneralNotification;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Str;

class NotificationService
{
    /**
     * Send a real-time notification to one or more users.
     *
     * Persists a database notification for in-app history and, when a
     * broadcast driver is configured (Pusher / Reverb), pushes it to the
     * recipient's private channel instantly.
     *
     * @param  array<int>|int  $userIds
     */
    public static function send(
        array|int $userIds,
        string $title,
        string $message,
        string $type = 'general',
        ?string $referenceType = null,
        ?int $referenceId = null,
        ?string $route = null,
    ): void {
        $ids = is_array($userIds) ? array_values(array_unique($userIds)) : [$userIds];
        $ids = array_filter($ids);

        if (empty($ids)) {
            return;
        }

        $users = User::canReceiveNotifications()->whereIn('id', $ids)->get();
        foreach ($users as $user) {
            try {
                if (! self::wantsNotification($user, $type)) {
                    continue;
                }

                $notification = new GeneralNotification(
                    title: $title,
                    message: $message,
                    type: $type,
                    referenceType: $referenceType,
                    referenceId: $referenceId,
                    route: $route,
                );
                $notification->id = (string) Str::uuid();
                $user->notify($notification);
                $user->notifications()->whereKey($notification->id)->update([
                    'remind_after' => now()->addMinutes(10),
                ]);

                DeliverUserNotification::dispatch($user->id, $notification->id)->afterCommit();
                broadcast(new NewNotification($user->id, $title, $message, $type, $referenceType, $referenceId, $route));
            } catch (\Throwable $e) {
                Log::warning('Could not send notification', ['user_id' => $user->id, 'error' => $e->getMessage()]);
            }
        }
    }

    public static function sendToAdministrators(
        User $actor,
        string $title,
        string $message,
        string $type,
        string $referenceType,
        int $referenceId,
        ?string $route = null,
    ): void {
        self::send(
            User::activeAdministrators()->whereKeyNot($actor->id)->pluck('id')->all(),
            $title,
            $message,
            $type,
            $referenceType,
            $referenceId,
            $route,
        );
    }

    public static function sendToFranchisePartners(
        string $title,
        string $message,
        ?string $referenceType = null,
        ?int $referenceId = null,
        ?int $franchiseId = null,
    ): void {
        $recipients = User::canReceiveNotifications()
            ->whereNotNull('franchise_id')
            ->whereHas('role', fn ($role) => $role->where('name', 'Franchise Partner'))
            ->when($franchiseId !== null, fn ($users) => $users->where('franchise_id', $franchiseId))
            ->pluck('id')
            ->all();

        self::send($recipients, $title, $message, 'system', $referenceType, $referenceId);
    }

    /**
     * Respect the user's opt-in preferences when they have been configured.
     */
    protected static function wantsNotification(User $user, string $type): bool
    {
        $prefs = $user->notification_preferences;

        if (! is_array($prefs) || empty($prefs)) {
            return true;
        }

        // Map notification types to preference keys.
        $key = match ($type) {
            'order', 'order_approved', 'order_declined', 'delivery' => 'orders',
            'payment', 'payment_verified', 'payment_accepted', 'payment_rejected', 'payment_due' => 'payments',
            'chat', 'support' => 'chat',
            'inventory', 'stock_alert' => 'inventory',
            default => null,
        };

        if ($key === null || ! array_key_exists($key, $prefs)) {
            return true;
        }

        return (bool) $prefs[$key];
    }

    public static function acknowledge(User $user, ?string $id = null): void
    {
        $user->unreadNotifications()
            ->whereNotNull('remind_after')
            ->when($id !== null, fn ($query) => $query->whereKey($id))
            ->update(['remind_after' => null]);
    }
}
